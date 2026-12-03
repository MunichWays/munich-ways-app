import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/api/settings_store.dart';
import 'package:munich_ways/model/place.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/model/route_transfer.dart';
import 'package:munich_ways/model/saved_route.dart';
import 'package:munich_ways/routing/oberbayern_coverage.dart';
import 'package:munich_ways/routing/routing_preferences.dart';
import 'package:munich_ways/routing/routing_provider.dart';
import 'package:munich_ways/routing/routing_service.dart';
import 'package:munich_ways/ui/map/map_route_state.dart';
import 'package:munich_ways/ui/map/map_screen_model.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('failed recalculation during navigation keeps the route and plan',
      () async {
    final provider = _Provider();
    final model = _Model(provider);
    addTearDown(model.dispose);
    final stop = Place('Zwischenziel', const LatLng(48.145, 11.575));
    model.setRoutePlan(
        start: Place('Start', model.position),
        stops: [stop],
        destination: Place('Ziel', const LatLng(48.15, 11.58)));
    await _settle();
    expect(await model.startNavigation(), isTrue);
    final shown = model.route;
    expect(shown.state, MapRouteState.SHOWN);
    model.updateWaypointProgress(stop.latLng);

    provider.fail = true;
    final failing = model.recalculateRoute();
    // The previous route stays usable while the new one is calculated.
    expect(model.route, same(shown));
    expect(model.routeRecalculationPending, isTrue);
    expect(await failing, RouteRecalculation.failed);
    expect(model.route, same(shown));
    expect(model.route.state, MapRouteState.SHOWN);
    expect(model.routeRecalculationPending, isFalse);
    expect(model.navigationActive, isTrue);
    // Stop names and progress must still match the retained route.
    expect(model.waypoints, [stop]);

    provider.fail = false;
    expect(await model.recalculateRoute(), RouteRecalculation.updated);
    expect(model.route, isNot(same(shown)));
    expect(model.route.state, MapRouteState.SHOWN);
    // The stop passed before the failed attempt is still dropped on success.
    expect(model.waypoints, isEmpty);
    expect(model.routeRecalculationPending, isFalse);
  });

  test('failed recalculation keeps an imported original route', () async {
    final transfer = RouteTransfer.fromJson(jsonDecode(
        await File('test_resources/routing/route-transfer.json')
            .readAsString()));
    final provider = _Provider()..fail = true;
    final model = _Model(provider)..position = transfer.plan.first.latLng;
    addTearDown(model.dispose);
    model.setSavedRoutePlan(SavedRoute(
        name: transfer.name,
        start: transfer.plan.first,
        stops: transfer.plan.sublist(1, transfer.plan.length - 1),
        destination: transfer.plan.last,
        snapshot: transfer));
    await _settle();
    expect(await model.startNavigation(), isTrue);
    expect(model.isOriginalRoute, isTrue);

    expect(await model.recalculateRoute(), RouteRecalculation.failed);
    expect(model.isOriginalRoute, isTrue);
    expect(model.route.route, same(transfer.route));
    expect(model.navigationActive, isTrue);

    provider.fail = false;
    expect(await model.recalculateRoute(), RouteRecalculation.updated);
    expect(model.isOriginalRoute, isFalse);
    expect(model.route.route, isNot(same(transfer.route)));
  });

  test('navigation recalculation starts at the supplied live fix', () async {
    final provider = _Provider();
    final model = _Model(provider);
    addTearDown(model.dispose);
    model.setRoutePlan(
        start: Place('Start', model.position),
        stops: const [],
        destination: Place('Ziel', const LatLng(48.15, 11.58)));
    await _settle();
    expect(await model.startNavigation(), isTrue);
    // A one-shot request would return a coarse/cached location elsewhere,
    // e.g. from before the rider turned around.
    model.position = const LatLng(48.141, 11.571);
    const live = LatLng(48.1425, 11.5735);
    expect(
        await model.recalculateRoute(
            startPosition: Position(
                latitude: live.latitude,
                longitude: live.longitude,
                timestamp: DateTime.now(),
                accuracy: 6,
                altitude: 0,
                altitudeAccuracy: 0,
                heading: 0,
                headingAccuracy: 0,
                speed: 4,
                speedAccuracy: 0)),
        RouteRecalculation.updated);
    expect(model.route.route!.points.first, live);
    // Without a live fix the existing one-shot fallback remains.
    expect(await model.recalculateRoute(), RouteRecalculation.updated);
    expect(model.route.route!.points.first, model.position);
  });

  test('the travel direction is only sent with the live fix as start',
      () async {
    // munichways-radlnavi #51: the new route starts the way the rider goes.
    final provider = _Provider();
    final model = _Model(provider);
    addTearDown(model.dispose);
    model.setRoutePlan(
        start: Place('Start', model.position),
        stops: const [],
        destination: Place('Ziel', const LatLng(48.15, 11.58)));
    await _settle();
    expect(await model.startNavigation(), isTrue);
    expect(provider.headings.single, isNull, reason: 'navigation start');
    final heading = RouteStartHeading.fromBearing(271.6)!;
    expect(
        await model.recalculateRoute(
            startPosition: Position(
                latitude: 48.1425,
                longitude: 11.5735,
                timestamp: DateTime.now(),
                accuracy: 6,
                altitude: 0,
                altitudeAccuracy: 0,
                heading: 0,
                headingAccuracy: 0,
                speed: 4,
                speedAccuracy: 0),
            urgent: true,
            startHeading: heading),
        RouteRecalculation.updated);
    expect(provider.headings.last, heading);
    expect(provider.headings.last.toString(), '272 deg ±45');
    // A one-shot fix may be older than the direction; it starts without.
    expect(await model.recalculateRoute(urgent: true, startHeading: heading),
        RouteRecalculation.updated);
    expect(provider.headings.last, isNull);
  });

  test('a newer plan supersedes a pending navigation recalculation', () async {
    final provider = _Provider();
    final model = _Model(provider);
    addTearDown(model.dispose);
    model.setRoutePlan(
        start: Place('Start', model.position),
        stops: const [],
        destination: Place('Ziel', const LatLng(48.15, 11.58)));
    await _settle();
    expect(await model.startNavigation(), isTrue);

    provider.fail = true;
    final pending = model.recalculateRoute();
    model.clearDestination();
    expect(model.routeRecalculationPending, isFalse);
    expect(await pending, RouteRecalculation.superseded);
    expect(model.destination, isNull);
  });
}

class _Settings extends SettingsStore {
  @override
  Future<SettingsData> load() async => SettingsData.defaults;
}

class _Coverage implements RoutingCoverage {
  @override
  Future<bool> contains(LatLng point) async => true;
}

class _Provider implements RoutingProvider {
  bool fail = false;
  final List<RouteStartHeading?> headings = [];
  @override
  Future<CycleRoute> route(List<LatLng> coordinates,
      {BRouterProfile profile = BRouterProfile.trekking,
      RouteStartHeading? startHeading}) async {
    headings.add(startHeading);
    if (fail) throw StateError('offline');
    return CycleRoute(coordinates, 1000, 300);
  }
}

class _Model extends MapScreenViewModel {
  _Model(_Provider provider)
      : super(
            store: _Settings(),
            setScreenAwake: (_) async {},
            routingService: RoutingService(
                radlNavi: provider,
                bRouter: provider,
                radlNaviCoverage: _Coverage()));
  LatLng position = const LatLng(48.14, 11.57);

  @override
  Future<void> onPressLocationBtn(
      {bool permissionCheck = true, bool followLocation = true}) async {
    locationState = LocationState.FOLLOW;
    notifyListeners();
  }

  @override
  Future<Position?> resolveRouteStartPosition() async => Position(
        latitude: position.latitude,
        longitude: position.longitude,
        timestamp: DateTime.now(),
        accuracy: 5,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0,
      );
}
