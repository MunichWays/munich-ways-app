// Field test 29.11.2026: waiting at lights with the screen off, Android
// fixes wandered 20 m and more beside the route. Displacement alone looks
// like movement; Doppler speed 0 shows the standstill. Drift while standing
// must not start "off route", while the same displacement when riding must.
import 'dart:math';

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

/// Rides 40 m north, then reports fixes moving 48 m east at [driftSpeed].
Future<List<String>> _rideThenDrift(WidgetTester tester,
    {required double driftSpeed}) async {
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
    }
    return 1;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(tts, null));

  await tester
      .runAsync(() => rootBundle.loadString(kOpenFreeMapLibertyStyleAsset));
  await tester.pumpWidget(ChangeNotifierProvider(
    create: (_) => AppThemeController(),
    child: MaterialApp(
        home: MapScreen(
      startupInteractionsEnabled: false,
      createViewModel: () =>
          MapScreenViewModel(store: _Settings(), munichwaysApi: _RatingsApi()),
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

  final model =
      tester.element(find.byType(MapLibreMap)).read<MapScreenViewModel>();
  model
    ..destination = Place('Ziel', const latlong.LatLng(48.15, 11.57))
    ..route = MapRoute(
      CycleRoute(
        const [latlong.LatLng(48.14, 11.57), latlong.LatLng(48.15, 11.57)],
        1000,
        300,
        maneuvers: const [
          RouteManeuver(
              location: latlong.LatLng(48.145, 11.57),
              type: 'turn',
              modifier: 'right',
              roadName: 'Laimer Straße',
              wayType: RouteWayType.road),
        ],
      ),
      MapRouteState.SHOWN,
    )
    ..locationState = LocationState.FOLLOW_AND_ROTATE_MAP;
  await model.startNavigation();
  await _frames(tester);

  final dynamic state = tester.state(find.byType(MapScreen));
  final start = DateTime.now();
  var second = 0;
  for (var north = 0.0; north <= 40; north += 4) {
    state.handleLocationFix(
        model, _fix(north, 0, start.add(Duration(seconds: second++)), 4.0));
    await tester.pump();
  }
  spoken.clear();
  for (var east = 8.0; east <= 48; east += 8) {
    state.handleLocationFix(model,
        _fix(40, east, start.add(Duration(seconds: second++)), driftSpeed));
    await tester.pump();
  }
  // Past the 2 s off-route display delay.
  await tester.pump(const Duration(seconds: 3));
  await tester.pump();
  final shown = find.textContaining('Route verlassen').evaluate().isNotEmpty;
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  return [if (shown) 'shown: Route verlassen', ...spoken];
}

void main() {
  testWidgets('drift while standing does not start off route', (tester) async {
    final result = await _rideThenDrift(tester, driftSpeed: 0);
    expect(result, isEmpty);
  });

  testWidgets('the same displacement while riding is off route',
      (tester) async {
    final result = await _rideThenDrift(tester, driftSpeed: 4);
    expect(result, contains('shown: Route verlassen'));
  });
}
