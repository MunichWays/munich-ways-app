import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/routing/oberbayern_coverage.dart';
import 'package:munich_ways/routing/routing_preferences.dart';
import 'package:munich_ways/routing/routing_provider.dart';
import 'package:munich_ways/routing/routing_service.dart';

void main() {
  const munich = LatLng(48.137, 11.575);
  const rosenheim = LatLng(47.856, 12.128);
  const berlin = LatLng(52.52, 13.405);

  test(
      'Discovery falls back on failure, recovers, and yields to explicit Direct',
      () async {
    final api = _DiscoveryProvider();
    final fallback = _FakeProvider();
    final service = RoutingService(
        radlNavi: api,
        bRouter: fallback,
        radlNaviCoverage: _FakeCoverage({munich, rosenheim}));
    Future<CycleRoute> request({bool direct = false}) =>
        service.route(const [munich, rosenheim],
            mode: RoutingMode.automatic,
            bRouterProfile: BRouterProfile.trekking,
            discovery: true,
            direct: direct);
    expect((await request()).analysisContext!.variant, 'discovery');
    expect(api.calls, 0);
    api.failDiscovery = true;
    await request();
    expect(fallback.calls, 1);
    expect(fallback.lastProfile, BRouterProfile.trekking);
    api.failDiscovery = false;
    expect((await request()).analysisContext!.variant, 'discovery');
    await request(direct: true);
    expect(api.directCalls, 1);
    expect(api.discoveryCalls, 3);
    await service.route(const [munich, berlin],
        mode: RoutingMode.automatic,
        bRouterProfile: BRouterProfile.trekking,
        discovery: true);
    expect(api.discoveryCalls, 3);
    expect(fallback.calls, 2);
  });

  test('the start heading reaches every RadlNavi variant, never BRouter',
      () async {
    final api = _DiscoveryProvider();
    final fallback = _FakeProvider();
    final service = RoutingService(
        radlNavi: api,
        bRouter: fallback,
        radlNaviCoverage: _FakeCoverage({munich, rosenheim}));
    final heading = RouteStartHeading.fromBearing(90)!;
    Future<CycleRoute> request(
            {bool direct = false,
            bool discovery = false,
            List<LatLng> coordinates = const [munich, rosenheim]}) =>
        service.route(coordinates,
            mode: RoutingMode.automatic,
            bRouterProfile: BRouterProfile.trekking,
            direct: direct,
            discovery: discovery,
            urgent: true,
            startHeading: heading);
    await request();
    await request(direct: true);
    await request(discovery: true);
    expect(api.headings, [heading, heading, heading]);

    // BRouter has no start direction: as before, outside coverage and on a
    // RadlNavi failure.
    await request(coordinates: const [munich, berlin]);
    api.fail = true;
    await request(direct: true);
    expect(fallback.headings, [null, null]);
  });

  test('automatic mode uses RadlNavi when all coordinates are covered',
      () async {
    final radlNavi = _FakeProvider();
    final bRouter = _FakeProvider();
    final service = RoutingService(
      radlNavi: radlNavi,
      bRouter: bRouter,
      radlNaviCoverage: _FakeCoverage({munich, rosenheim}),
    );

    await service.route(
      const [munich, rosenheim],
      mode: RoutingMode.automatic,
      bRouterProfile: BRouterProfile.trekking,
    );

    expect(radlNavi.calls, 1);
    expect(bRouter.calls, 0);
  });

  test('automatic mode uses BRouter when one coordinate is outside', () async {
    final radlNavi = _FakeProvider();
    final bRouter = _FakeProvider();
    final service = RoutingService(
      radlNavi: radlNavi,
      bRouter: bRouter,
      radlNaviCoverage: _FakeCoverage({munich}),
    );

    await service.route(
      const [munich, berlin],
      mode: RoutingMode.automatic,
      bRouterProfile: BRouterProfile.fastBike,
    );

    expect(radlNavi.calls, 0);
    expect(bRouter.calls, 1);
    expect(bRouter.lastProfile, BRouterProfile.fastBike);
  });

  test('legacy shortest uses fastbike when direct provider is unavailable',
      () async {
    final radlNavi = _FakeProvider();
    final bRouter = _FakeProvider();
    final service = RoutingService(
      radlNavi: radlNavi,
      bRouter: bRouter,
      radlNaviCoverage: _FakeCoverage({munich, rosenheim}),
    );

    await service.route(
      const [munich, rosenheim],
      mode: RoutingMode.bRouterEverywhere,
      bRouterProfile: BRouterProfile.shortest,
    );

    expect(radlNavi.calls, 0);
    expect(bRouter.lastProfile, BRouterProfile.fastBike);
  });

  test(
      'unsupported direct fallback fails once and recovers on the next request',
      () async {
    final failure = StateError('BRouter temporarily unavailable');
    final radlNavi = _FakeProvider();
    final bRouter = _FakeProvider(error: failure);
    final service = RoutingService(
      radlNavi: radlNavi,
      bRouter: bRouter,
      radlNaviCoverage: _FakeCoverage({munich, rosenheim}),
    );

    Future<CycleRoute> request() => service.route(
          const [munich, rosenheim],
          mode: RoutingMode.automatic,
          bRouterProfile: BRouterProfile.trekking,
          direct: true,
        );

    await expectLater(request(), throwsA(same(failure)));
    expect(radlNavi.calls, 0);
    expect(bRouter.calls, 1);
    expect(bRouter.lastProfile, BRouterProfile.fastBike);

    bRouter.error = null;
    expect(await request(), isA<CycleRoute>());
    expect(radlNavi.calls, 0);
    expect(bRouter.calls, 2);
  });

  test('falls back to BRouter after a RadlNavi error', () async {
    final radlNavi = _FakeProvider(error: Exception('unavailable'));
    final bRouter = _FakeProvider();
    final service = RoutingService(
      radlNavi: radlNavi,
      bRouter: bRouter,
      radlNaviCoverage: _FakeCoverage({munich, rosenheim}),
    );

    await service.route(
      const [munich, rosenheim],
      mode: RoutingMode.automatic,
      bRouterProfile: BRouterProfile.trekking,
    );

    expect(radlNavi.calls, 1);
    expect(bRouter.calls, 1);
  });

  test('falls back to BRouter after the RadlNavi timeout', () async {
    final radlNavi = _FakeProvider(result: Completer<CycleRoute>().future);
    final bRouter = _FakeProvider();
    final service = RoutingService(
      radlNavi: radlNavi,
      bRouter: bRouter,
      radlNaviCoverage: _FakeCoverage({munich, rosenheim}),
      requestTimeout: const Duration(milliseconds: 10),
    );

    await service.route(
      const [munich, rosenheim],
      mode: RoutingMode.automatic,
      bRouterProfile: BRouterProfile.trekking,
    );

    expect(bRouter.calls, 1);
  });

  test('a long route across Bavaria waits up to 60 s for RadlNavi (#55)',
      () async {
    const wuerzburg = LatLng(49.794, 9.929);
    const passau = LatLng(48.575, 13.461);
    expect(RoutingService.isLongRoute(const [munich, rosenheim]), isFalse);
    expect(RoutingService.isLongRoute(const [wuerzburg, passau]), isTrue);
    expect(
        RoutingService.isLongRoute(const [munich, rosenheim, munich]), isTrue);

    final service = RoutingService(
      radlNavi: _FakeProvider(result: Completer<CycleRoute>().future),
      bRouter: _FakeProvider(),
      radlNaviCoverage: _FakeCoverage({munich, rosenheim, wuerzburg, passau}),
      requestTimeout: const Duration(milliseconds: 10),
      longRouteRequestTimeout: const Duration(milliseconds: 300),
    );
    expect(
        RoutingService(
          radlNavi: _FakeProvider(),
          bRouter: _FakeProvider(),
          radlNaviCoverage: _FakeCoverage({munich}),
        ).longRouteRequestTimeout,
        const Duration(seconds: 60));
    Future<Duration> fallbackAfter(List<LatLng> points) async {
      final watch = Stopwatch()..start();
      await service.route(points,
          mode: RoutingMode.automatic, bRouterProfile: BRouterProfile.trekking);
      return watch.elapsed;
    }

    expect(await fallbackAfter(const [munich, rosenheim]),
        lessThan(const Duration(milliseconds: 250)));
    expect(await fallbackAfter(const [wuerzburg, passau]),
        greaterThanOrEqualTo(const Duration(milliseconds: 290)));
  });

  test(
      'an urgent recalculation waits 20 s for RadlNavi (field test 02.12.2026)',
      () {
    final service = RoutingService(
      radlNavi: _FakeProvider(),
      bRouter: _FakeProvider(),
      radlNaviCoverage: _FakeCoverage({munich}),
    );
    // 10.6-13.2 s answers fell back to BRouter at the former 10 s.
    expect(service.urgentRequestTimeout, const Duration(seconds: 20));
    expect(
        service.urgentRequestTimeout, lessThan(service.bRouterRequestTimeout));
  });

  test('an urgent recalculation uses the shorter budgets', () async {
    final stalled = Completer<CycleRoute>();
    final stalledFallback = Completer<CycleRoute>();
    final service = RoutingService(
      radlNavi: _FakeProvider(result: stalled.future),
      bRouter: _FakeProvider(result: stalledFallback.future),
      radlNaviCoverage: _FakeCoverage({munich, rosenheim}),
      urgentRequestTimeout: const Duration(milliseconds: 10),
      urgentBRouterRequestTimeout: const Duration(milliseconds: 10),
    );
    // The default budgets (20 s + 75 s) would keep this pending.
    await expectLater(
        service.route(const [munich, rosenheim],
            mode: RoutingMode.automatic,
            bRouterProfile: BRouterProfile.trekking,
            urgent: true),
        throwsA(isA<TimeoutException>()));

    final quickFallback = _FakeProvider();
    final fallbackService = RoutingService(
      radlNavi: _FakeProvider(result: Completer<CycleRoute>().future),
      bRouter: quickFallback,
      radlNaviCoverage: _FakeCoverage({munich, rosenheim}),
      urgentRequestTimeout: const Duration(milliseconds: 10),
    );
    await fallbackService.route(const [munich, rosenheim],
        mode: RoutingMode.automatic,
        bRouterProfile: BRouterProfile.trekking,
        urgent: true);
    expect(quickFallback.calls, 1);
  });

  test(
      'persisted shortest and explicit direct use RadlNavi with fastbike fallback',
      () async {
    final primary = _DirectProvider();
    final fallback = _FakeProvider();
    final service = RoutingService(
        radlNavi: primary,
        bRouter: fallback,
        radlNaviCoverage: _FakeCoverage({munich, rosenheim}));
    await service.route([munich, rosenheim],
        mode: RoutingMode.bRouterEverywhere,
        bRouterProfile: BRouterProfile.shortest);
    expect(primary.directCalls, 1);
    expect(primary.calls, 0);
    expect(fallback.calls, 0);
    primary.fail = true;
    await service.route([munich, rosenheim],
        mode: RoutingMode.automatic,
        bRouterProfile: BRouterProfile.fastBike,
        direct: true);
    expect(fallback.lastProfile, BRouterProfile.fastBike);
    primary.fail = false;
    await service.route([munich, rosenheim],
        mode: RoutingMode.automatic,
        bRouterProfile: BRouterProfile.trekking,
        direct: true);
    expect(primary.directCalls, 3);
    expect(fallback.calls, 1);
    await service.route([munich, berlin],
        mode: RoutingMode.automatic,
        bRouterProfile: BRouterProfile.trekking,
        direct: true);
    expect(primary.directCalls, 3);
    expect(fallback.lastProfile, BRouterProfile.fastBike);
  });

  test('direct has its own timeout and falls back when its budget expires',
      () async {
    final pending = Completer<CycleRoute>();
    final primary = _DirectProvider(result: pending.future);
    final fallback = _FakeProvider();
    final service = RoutingService(
        radlNavi: primary,
        bRouter: fallback,
        radlNaviCoverage: _FakeCoverage({munich, rosenheim}),
        requestTimeout: const Duration(milliseconds: 1),
        directRequestTimeout: const Duration(seconds: 2));
    final request = service.route([munich, rosenheim],
        mode: RoutingMode.automatic,
        bRouterProfile: BRouterProfile.trekking,
        direct: true);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(fallback.calls, 0);
    final direct = CycleRoute([munich, rosenheim], 100, 20);
    pending.complete(direct);
    expect(await request, same(direct));

    final stalled = Completer<CycleRoute>();
    final timedService = RoutingService(
        radlNavi: _DirectProvider(result: stalled.future),
        bRouter: fallback,
        radlNaviCoverage: _FakeCoverage({munich, rosenheim}),
        directRequestTimeout: const Duration(milliseconds: 10));
    await timedService.route([munich, rosenheim],
        mode: RoutingMode.automatic,
        bRouterProfile: BRouterProfile.trekking,
        direct: true);
    expect(fallback.calls, 1);
    expect(fallback.lastProfile, BRouterProfile.fastBike);
    stalled.complete(direct);
  });

  testWidgets('bundled Oberbayern polygon contains Munich but not Berlin',
      (tester) async {
    final coverage = OberbayernCoverage();

    final geoJson = await coverage.featureCollection;
    expect(geoJson['type'], 'FeatureCollection');
    final features = geoJson['features'] as List<dynamic>;
    expect(features, hasLength(1));
    expect(
      (features.single as Map<String, dynamic>)['geometry']['type'],
      'Polygon',
    );
    expect(await coverage.contains(munich), isTrue);
    expect(await coverage.contains(berlin), isFalse);
  });
}

class _FakeCoverage implements RoutingCoverage {
  _FakeCoverage(this.covered);

  final Set<LatLng> covered;

  @override
  Future<bool> contains(LatLng point) async => covered.contains(point);
}

class _FakeProvider implements RoutingProvider {
  _FakeProvider({
    this.error,
    Future<CycleRoute>? result,
  }) : _result = result;

  Object? error;
  final Future<CycleRoute>? _result;
  int calls = 0;
  BRouterProfile? lastProfile;
  final List<RouteStartHeading?> headings = [];

  @override
  Future<CycleRoute> route(
    List<LatLng> coordinates, {
    BRouterProfile profile = BRouterProfile.trekking,
    RouteStartHeading? startHeading,
  }) async {
    calls++;
    lastProfile = profile;
    headings.add(startHeading);
    if (error case final error?) throw error;
    final result = _result;
    if (result != null) return result;
    return CycleRoute(
      coordinates,
      100,
      20,
    );
  }
}

class _DirectProvider extends _FakeProvider implements DirectRoutingProvider {
  _DirectProvider({this.result});
  final Future<CycleRoute>? result;
  int directCalls = 0;
  bool fail = false;
  @override
  Future<CycleRoute> routeDirect(List<LatLng> coordinates,
      {RouteStartHeading? startHeading}) async {
    directCalls++;
    headings.add(startHeading);
    if (fail) throw StateError('unavailable');
    if (result != null) return result!;
    return CycleRoute(coordinates, 100, 20);
  }
}

class _DiscoveryProvider extends _DirectProvider
    implements DiscoveryRoutingProvider {
  int discoveryCalls = 0;
  bool failDiscovery = false;
  @override
  Future<CycleRoute> routeDiscovery(List<LatLng> coordinates,
      {RouteStartHeading? startHeading}) async {
    discoveryCalls++;
    headings.add(startHeading);
    if (failDiscovery) throw StateError('Discovery unavailable');
    return CycleRoute(coordinates, 120, 30,
        analysisContext: RouteAnalysisContext(const [], variant: 'discovery'));
  }
}
