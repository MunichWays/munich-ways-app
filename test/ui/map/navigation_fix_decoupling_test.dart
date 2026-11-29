// Field test: with the screen off, instructions came about 10 m late. Each
// GPS fix used to be evaluated only after the native map calls for the
// previous fix had finished. Guidance must not wait for map rendering.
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

/// Native map stand-in whose position-layer call can stall, as when the map
/// view is not drawn.
class _StallingPlatform extends MapLibrePlatform {
  Completer<void>? stall;
  int sourceQueries = 0;

  @override
  Future<List<String>> getSourceIds() async {
    sourceQueries++;
    final pending = stall;
    if (pending != null) await pending.future;
    return [];
  }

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

geo.Position _fix(double latitude, DateTime time) => geo.Position(
    latitude: latitude,
    longitude: 11.57,
    timestamp: time,
    accuracy: 5,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 1,
    speed: 4,
    speedAccuracy: 1);

void main() {
  testWidgets('a new fix is evaluated while map rendering is stalled',
      (tester) async {
    stubWakelock();
    final oldSettings = settingsStore;
    settingsStore = _Settings();
    addTearDown(() => settingsStore = oldSettings);
    final platform = _StallingPlatform();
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
        createViewModel: () => MapScreenViewModel(
            store: _Settings(), munichwaysApi: _RatingsApi()),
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
                location: latlong.LatLng(48.141, 11.57),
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
    spoken.clear();

    final dynamic state = tester.state(find.byType(MapScreen));
    final stall = Completer<void>();
    platform.stall = stall;
    final start = DateTime.now();
    state.handleLocationFix(model, _fix(48.14, start));
    await tester.pump();
    // Rendering of the first fix is now blocked in a native map call.
    expect(platform.sourceQueries, greaterThan(0));
    final queries = platform.sourceQueries;

    // 33 m on: the start gate opens and the first instruction is due.
    state.handleLocationFix(
        model, _fix(48.1403, start.add(const Duration(seconds: 1))));
    await tester.pump();
    await tester.pump();
    expect(spoken.where((text) => text.contains('rechts')), isNotEmpty,
        reason: '$spoken');
    // The map has not drawn the newer fix yet; it only coalesces.
    expect(platform.sourceQueries, queries);

    stall.complete();
    platform.stall = null;
    await _frames(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
