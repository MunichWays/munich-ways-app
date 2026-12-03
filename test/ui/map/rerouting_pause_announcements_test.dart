// Field test 30.11.2026: after three recalculations the rider was not
// following, yet "no reliable directions ... paused" was repeated every
// 30 s, and "last automatic recalculation" plus the pause notice repeated
// each other. The pause is now spoken once, when the third route is left.
import 'dart:math';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:latlong2/latlong.dart' as latlong;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:munich_ways/api/munichways/munichways_api.dart';
import 'package:munich_ways/api/settings_store.dart';
import 'package:munich_ways/model/place.dart';
import 'package:munich_ways/model/polyline.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/model/street_details.dart';
import 'package:munich_ways/routing/routing_provider.dart';
import 'package:munich_ways/ui/app_theme_controller.dart';
import 'package:munich_ways/ui/map/map_route_state.dart';
import 'package:munich_ways/ui/map/map_screen.dart';
import 'package:munich_ways/ui/map/map_screen_model.dart';
import 'package:munich_ways/ui/map/vector_basemap_constants.dart';
import 'package:provider/provider.dart';

import '../../support/wakelock_stub.dart';

class _Settings extends SettingsStore {
  @override
  Future<void> saveMap3dEnabled(bool enabled) async {}
  @override
  Future<SettingsData> load() async => SettingsData.defaults;
}

class _RatingsApi extends MunichwaysApi {
  @override
  Stream<Set<MPolyline>> getRadlvorrangnetzUpdates({
    Duration? responseTimeout,
    bool forceRefresh = false,
  }) async* {
    yield <MPolyline>{};
  }

  @override
  Future<Map<String, StreetDetails>> getStreetDetails(
          {bool forceRefresh = false}) async =>
      {};
}

const _initial = CameraPosition(target: LatLng(48.14, 11.57), zoom: 16);

class _Platform extends MapLibrePlatform {
  @override
  Future<List<String>> getSourceIds() async => [];

  @override
  Future<List<String>> getLayerIds() async => [];

  @override
  Future<bool?> moveCamera(CameraUpdate cameraUpdate) async => true;

  @override
  Future<bool?> animateCamera(CameraUpdate cameraUpdate,
          {Duration? duration}) async =>
      true;

  @override
  Future<CameraPosition?> queryCameraPosition() async => _initial;

  @override
  Widget buildView(
          Map<String, dynamic> creationParams,
          OnPlatformViewCreatedCallback onPlatformViewCreated,
          Set<Factory<OneSequenceGestureRecognizer>>? gestureRecognizers) =>
      const SizedBox.expand();

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

Future<void> _frames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump();
}

const _metersPerDegree = 111320.0;

geo.Position _fix(double north, double east, DateTime time, double speed) =>
    geo.Position(
        latitude: 48.14 + north / _metersPerDegree,
        longitude: 11.57 + east / (_metersPerDegree * cos(48.14 * pi / 180)),
        timestamp: time,
        accuracy: 5,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 1,
        speed: speed,
        speedAccuracy: 1);

/// Recalculation always yields a new route north of the rider, who keeps
/// riding east: every route is left again, as in the field test at 14:09.
class _Model extends MapScreenViewModel {
  _Model() : super(store: _Settings(), munichwaysApi: _RatingsApi());

  int recalculations = 0;
  latlong.LatLng current = const latlong.LatLng(48.14, 11.57);

  @override
  Future<RouteRecalculation> recalculateRoute(
      {geo.Position? startPosition,
      bool urgent = false,
      RouteStartHeading? startHeading}) async {
    recalculations++;
    final start = startPosition == null
        ? current
        : latlong.LatLng(startPosition.latitude, startPosition.longitude);
    route = MapRoute(_northRoute(start), MapRouteState.SHOWN);
    return RouteRecalculation.updated;
  }
}

CycleRoute _northRoute(latlong.LatLng start) => CycleRoute(
      [start, latlong.LatLng(start.latitude + 0.01, start.longitude)],
      1112,
      300,
      maneuvers: [
        RouteManeuver(
            location: latlong.LatLng(start.latitude + 0.005, start.longitude),
            type: 'turn',
            modifier: 'right',
            roadName: 'Laimer Straße',
            wayType: RouteWayType.road),
      ],
    );

typedef _Ride = ({
  _Model model,
  List<String> spoken,
  Future<void> Function(double north, double east) fix,
});

/// Starts navigation north and returns a 1 Hz fix feeder at 4 m/s.
Future<_Ride> _startRide(WidgetTester tester) async {
  stubWakelock();
  final oldSettings = settingsStore;
  settingsStore = _Settings();
  addTearDown(() => settingsStore = oldSettings);
  final platform = _Platform();
  final oldFactory = MapLibrePlatform.createInstance;
  MapLibrePlatform.createInstance = () => platform;
  addTearDown(() => MapLibrePlatform.createInstance = oldFactory);
  const tts = MethodChannel('flutter_tts');
  final spoken = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(tts, (call) async {
    if (call.method == 'speak') {
      spoken.add(call.arguments is String
          ? call.arguments as String
          : (call.arguments as Map)['text'] as String);
      // Like the platform: report the prompt as spoken.
      scheduleMicrotask(() => messenger.handlePlatformMessage(
          tts.name,
          tts.codec.encodeMethodCall(const MethodCall('speak.onComplete')),
          (_) {}));
    }
    return 1;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(tts, null));

  await tester
      .runAsync(() => rootBundle.loadString(kOpenFreeMapLibertyStyleAsset));
  late _Model model;
  await tester.pumpWidget(ChangeNotifierProvider(
    create: (_) => AppThemeController(),
    child: MaterialApp(
        home: MapScreen(
      startupInteractionsEnabled: false,
      createViewModel: () => model = _Model(),
    )),
  ));
  await tester.runAsync(() async {
    await rootBundle.loadString(kOpenFreeMapLibertyStyleAsset);
    await settingsStore.load();
  });
  await tester.pump();
  final map = tester.widget<MapLibreMap>(find.byType(MapLibreMap));
  final controller = MapLibreMapController(
      maplibrePlatform: platform,
      initialCameraPosition: _initial,
      annotationOrder: const [],
      annotationConsumeTapEvents: const [],
      onCameraMove: map.onCameraMove,
      onCameraIdle: map.onCameraIdle);
  addTearDown(controller.dispose);
  map.onMapCreated!(controller);
  map.onStyleLoadedCallback!();
  await _frames(tester);

  model
    ..destination = Place('Ziel', const latlong.LatLng(48.15, 11.57))
    ..route = MapRoute(
        _northRoute(const latlong.LatLng(48.14, 11.57)), MapRouteState.SHOWN)
    ..locationState = LocationState.FOLLOW_AND_ROTATE_MAP;
  await model.startNavigation();
  await _frames(tester);

  final dynamic state = tester.state(find.byType(MapScreen));
  final start = DateTime.now();
  var second = 0;
  Future<void> fix(double north, double east) async {
    model.current = latlong.LatLng(48.14 + north / _metersPerDegree,
        11.57 + east / (_metersPerDegree * cos(48.14 * pi / 180)));
    state.handleLocationFix(
        model, _fix(north, east, start.add(Duration(seconds: second++)), 4));
    await tester.pump(const Duration(seconds: 1));
  }

  for (var north = 0.0; north <= 40; north += 4) {
    await fix(north, 0);
  }
  spoken.clear();
  return (model: model, spoken: spoken, fix: fix);
}

void main() {
  testWidgets(
      'three ignored recalculations: one pause notice, then quiet riding',
      (tester) async {
    final ride = await _startRide(tester);
    // Riding east, away from every new route, for about four minutes.
    for (var east = 4.0; east <= 1000; east += 4) {
      await ride.fix(40, east);
    }

    expect(ride.model.recalculations, 3);
    final status = ride.spoken
        .where((text) =>
            text.startsWith('Route verlassen') ||
            text.contains('Neuberechnung') ||
            text.contains('Karte beachten'))
        .toList();
    expect(status, [
      'Route verlassen. Neuberechnung folgt.',
      'Route verlassen.',
      'Route verlassen.',
      'Automatische Neuberechnung pausiert.',
    ]);
    expect(find.text('Neuberechnung pausiert - Karte beachten'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'under a bridge the recalculation waits for a consistent position',
      (tester) async {
    // Field test 30.11.2026, 14:01: rerouted from jumping fixes under the
    // Donnersberger bridge, the new route started 20 m beside the rider.
    final ride = await _startRide(tester);
    var east = 0.0;
    // Fixes jump 12 m per second at a measured 4 m/s.
    for (var i = 0; i < 40; i++) {
      await ride.fix(40, east += 12);
    }
    expect(ride.model.recalculations, 0, reason: 'never from a jumping fix');
    expect(find.text('Position ungenau - Neuberechnung folgt'), findsWidgets);
    expect(
        ride.spoken.where(
            (text) => text == 'Position ungenau. Neue Route folgt gleich.'),
        hasLength(1));
    // Out of the underpass: consistent fixes again.
    await ride.fix(40, east += 4);
    await ride.fix(40, east += 4);
    expect(ride.model.recalculations, 0);
    await ride.fix(40, east += 4);
    expect(ride.model.recalculations, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('the recalculation waits at most 30 s', (tester) async {
    final ride = await _startRide(tester);
    var east = 0.0;
    for (var i = 0; i < 60; i++) {
      await ride.fix(40, east += 12);
    }
    expect(ride.model.recalculations, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  // Widget tests feed fixes 1 s apart without advancing the wall clock, so
  // the travel direction stays unknown here; direction decisions are covered
  // in first_instruction_gate_test.dart.
  group('first instruction after a recalculation', () {
    bool firstInstruction(String text) => text.contains('Laimer Straße');

    Future<double> rideUntilRecalculated(_Ride ride) async {
      var east = 0.0;
      while (ride.model.recalculations == 0 && east < 400) {
        await ride.fix(40, east += 4);
      }
      expect(ride.model.recalculations, 1);
      return east;
    }

    testWidgets('is not spoken at once without a fitting direction',
        (tester) async {
      // Field test 30.11.2026, 17:55: the new route was announced at once,
      // although it did not fit the rider's direction.
      final ride = await _startRide(tester);
      final start = await rideUntilRecalculated(ride);
      await ride.fix(40, start + 4);
      await ride.fix(40, start + 8);
      expect(ride.spoken.where(firstInstruction), isEmpty);
      // Following the new route: spoken within the 15 s limit at the latest.
      for (var north = 44.0; north <= 104; north += 4) {
        await ride.fix(north, start + 8);
      }
      expect(ride.spoken.where(firstInstruction), hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('is dropped when the new route is never followed',
        (tester) async {
      final ride = await _startRide(tester);
      var east = await rideUntilRecalculated(ride);
      for (var i = 0; i < 20; i++) {
        await ride.fix(40, east += 4);
      }
      expect(ride.spoken.where(firstInstruction), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('waits while the position jumps after the recalculation',
        (tester) async {
      final ride = await _startRide(tester);
      final start = await rideUntilRecalculated(ride);
      // Into an underpass along the new route: fixes jump 12 m per second.
      var north = 40.0;
      for (var i = 0; i < 5; i++) {
        await ride.fix(north += 12, start);
      }
      expect(ride.spoken.where(firstInstruction), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
