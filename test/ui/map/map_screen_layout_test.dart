import 'package:geolocator/geolocator.dart' as geo;
import 'package:munich_ways/ui/app_theme_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:munich_ways/ui/map/map_overlay/map_navigation_header_bar.dart';
import 'package:munich_ways/ui/map/map_attribution.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:latlong2/latlong.dart' as latlong;
import 'package:munich_ways/api/settings_store.dart';
import 'package:munich_ways/model/place.dart';
import 'package:munich_ways/model/map_background.dart';
import 'package:munich_ways/ui/map/aerial_map_style.dart';
import 'dart:convert';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/ui/map/map_screen.dart';
import 'package:munich_ways/ui/map/map_screen_model.dart';
import 'package:munich_ways/ui/map/map_route_state.dart';
import 'package:munich_ways/ui/map/vector_basemap_constants.dart';
import 'package:provider/provider.dart';

import '../../support/wakelock_stub.dart';

class _SettingsStore extends SettingsStore {
  @override
  Future<SettingsData> load() async => SettingsData.defaults;

  @override
  Future<void> saveVoiceGuidanceEnabled(bool enabled) async {}

  @override
  Future<void> saveMapSettings(
      {required bool showZoomButtons,
      required String sidePanelEdgeName,
      MapBackground? mapBackground,
      bool? showMapButton,
      bool? radlvorrangnetzVisible,
      bool? gesamtnetzVisible}) async {}
}

// Start speech now requires an actual fresh fix; route geometry alone is not GPS.
class _NavigationFixGeolocator extends geo.GeolocatorPlatform {
  final requestedSettings = <geo.LocationSettings?>[];
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<geo.LocationPermission> checkPermission() async =>
      geo.LocationPermission.whileInUse;
  @override
  Stream<geo.Position> getPositionStream(
      {geo.LocationSettings? locationSettings}) {
    requestedSettings.add(locationSettings);
    return Stream.value(geo.Position(
        latitude: 48.14,
        longitude: 11.57,
        timestamp: DateTime.now(),
        accuracy: 5,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0));
  }
}

class _MapChoiceModel extends MapScreenViewModel {
  _MapChoiceModel()
      : super(store: _SettingsStore(), setScreenAwake: (_) async {});
  @override
  void startInitialLoad() {}
}

class _LayoutMapPlatform extends MapLibrePlatform {
  // Retain the real MapLibre widget and its layout, without a native GL engine.
  @override
  Widget buildView(
          Map<String, dynamic> creationParams,
          OnPlatformViewCreatedCallback onPlatformViewCreated,
          Set<Factory<OneSequenceGestureRecognizer>>? gestureRecognizers) =>
      const SizedBox.expand(child: ColoredBox(color: Colors.transparent));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

void main() {
  testWidgets(
      'background switches preserve the current camera and aerial choice across theme changes',
      (tester) async {
    final originalSettings = settingsStore;
    settingsStore = _SettingsStore();
    addTearDown(() => settingsStore = originalSettings);
    final originalMapFactory = MapLibrePlatform.createInstance;
    MapLibrePlatform.createInstance = () => _LayoutMapPlatform();
    addTearDown(() => MapLibrePlatform.createInstance = originalMapFactory);
    const ttsChannel = MethodChannel('flutter_tts');
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(ttsChannel, (_) async => 1);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(ttsChannel, null));
    await tester
        .runAsync(() => rootBundle.loadString(kOpenFreeMapLibertyStyleAsset));
    late _MapChoiceModel model;
    final screen = MapScreen(
        startupInteractionsEnabled: false,
        createViewModel: () => model = _MapChoiceModel());
    await tester.pumpWidget(MaterialApp(home: screen));
    await tester.runAsync(() async {
      await settingsStore.load();
    });
    await tester.pump();
    final original = tester.widget<MapLibreMap>(find.byType(MapLibreMap));
    const camera = CameraPosition(
        target: LatLng(48.16, 11.59), zoom: 18.25, bearing: 73, tilt: 24);
    original.onCameraMove!(camera);
    model.setMapBackground(MapBackground.aerial);
    await tester.runAsync(() async {
      await rootBundle.loadString(kOpenFreeMapLibertyStyleAsset);
    });
    await tester.pump();
    final aerial = tester.widget<MapLibreMap>(find.byType(MapLibreMap));
    expect(aerial.key, isNot(original.key));
    expect(aerial.initialCameraPosition, camera);
    expect((jsonDecode(aerial.styleString) as Map)['sources']['bavaria-aerial'],
        isNotNull);
    // Callbacks from the disposed map must not replace the retained camera.
    original.onCameraMove!(const CameraPosition(target: LatLng(0, 0), zoom: 3));
    model.setMapBackground(MapBackground.cyclingRating);
    model.setMapBackground(MapBackground.aerial);
    await tester.runAsync(() async {
      await rootBundle.loadString(kOpenFreeMapLibertyStyleAsset);
    });
    await tester.pump();
    final latest = tester.widget<MapLibreMap>(find.byType(MapLibreMap));
    expect(latest.initialCameraPosition, camera);
    expect((jsonDecode(latest.styleString) as Map)['sources']['bavaria-aerial'],
        isNotNull);
    model.locationState = LocationState.FOLLOW_AND_ROTATE_MAP;
    await model.startNavigation();
    model.setMapBackground(MapBackground.cyclingRating);
    expect(model.mapBackground, MapBackground.aerial);
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: screen));
    await tester.runAsync(() async {
      await rootBundle.loadString(kOpenFreeMapLibertyStyleAsset);
    });
    await tester.pump();
    final dark = tester.widget<MapLibreMap>(find.byType(MapLibreMap));
    expect(
        (jsonDecode(dark.styleString) as Map)['sources']['bavaria-aerial']
            ['attribution'],
        bavariaAerialAttribution);
    expect(dark.initialCameraPosition, camera);
    expect(model.navigationStarted, isTrue);
    expect(find.byTooltip('Karte auswählen'), findsNothing);
    model.pauseNavigation();
    await tester.pump();
    model.setMapBackground(MapBackground.cyclingRating);
    await tester.runAsync(() async {
      await rootBundle.loadString(kOpenFreeMapLibertyStyleAsset);
    });
    await tester.pump();
    final paused = tester.widget<MapLibreMap>(find.byType(MapLibreMap));
    expect((jsonDecode(paused.styleString) as Map)['sources']['bavaria-aerial'],
        isNull);
    expect(paused.initialCameraPosition, camera);
    expect(model.navigationPaused, isTrue);
    expect(find.byTooltip('Karte auswählen'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  for (final scenario in [
    'spoken',
    'muted',
    'map-only',
    'speech failure',
    'permission enables speech',
  ]) {
    testWidgets('navigation start preview: $scenario', (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      stubWakelock();
      final originalGeolocator = geo.GeolocatorPlatform.instance;
      final geolocator = _NavigationFixGeolocator();
      geo.GeolocatorPlatform.instance = geolocator;
      addTearDown(() => geo.GeolocatorPlatform.instance = originalGeolocator);
      final originalSettings = settingsStore;
      settingsStore = _SettingsStore();
      addTearDown(() => settingsStore = originalSettings);
      final originalMapFactory = MapLibrePlatform.createInstance;
      MapLibrePlatform.createInstance = () => _LayoutMapPlatform();
      addTearDown(() => MapLibrePlatform.createInstance = originalMapFactory);
      const ttsChannel = MethodChannel('flutter_tts');
      const notificationChannel =
          MethodChannel('com.munichways.app/notification_permission');
      final messenger = tester.binding.defaultBinaryMessenger;
      final spoken = <String>[];
      var failSpeech = scenario == 'speech failure';
      messenger.setMockMethodCallHandler(ttsChannel, (call) async {
        if (call.method == 'speak') {
          spoken.add(call.arguments is String
              ? call.arguments as String
              : (call.arguments as Map)['text'] as String);
          if (failSpeech) {
            throw PlatformException(code: 'temporarily_unavailable');
          }
        }
        return 1;
      });
      messenger.setMockMethodCallHandler(notificationChannel, (call) async {
        if (call.method == 'isGranted') {
          return scenario != 'permission enables speech';
        }
        return true;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(ttsChannel, null);
        messenger.setMockMethodCallHandler(notificationChannel, null);
      });
      await tester
          .runAsync(() => rootBundle.loadString(kOpenFreeMapLibertyStyleAsset));
      await tester.pumpWidget(ChangeNotifierProvider(
        create: (_) => AppThemeController(),
        child: const MaterialApp(
            home: MapScreen(startupInteractionsEnabled: false)),
      ));
      await tester.runAsync(() async {
        await rootBundle.loadString(kOpenFreeMapLibertyStyleAsset);
        await settingsStore.load();
      });
      await tester.pump();
      final model =
          tester.element(find.byType(MapLibreMap)).read<MapScreenViewModel>();
      model
        ..destination = Place('Ziel', const latlong.LatLng(48.15, 11.57))
        ..route = MapRoute(
          CycleRoute(
            const [latlong.LatLng(48.14, 11.57), latlong.LatLng(48.15, 11.57)],
            1000,
            300,
            supportsVoiceGuidance: scenario != 'map-only',
            maneuvers: const [
              RouteManeuver(
                  location: latlong.LatLng(48.141, 11.57),
                  type: 'turn',
                  modifier: 'right',
                  roadName: 'Laimer Straße',
                  wayType: RouteWayType.road),
              RouteManeuver(
                  location: latlong.LatLng(48.143, 11.57),
                  type: 'turn',
                  modifier: 'left'),
            ],
          ),
          MapRouteState.SHOWN,
        )
        ..locationState = LocationState.FOLLOW_AND_ROTATE_MAP
        ..toggleGesamtnetzVisible();
      // The regular start must speak with fresh-install settings, without a
      // speaker tap or an Android notification permission grant.
      expect(model.voiceGuidanceEnabled, isTrue);
      if (scenario == 'muted' || scenario == 'permission enables speech') {
        model.setVoiceGuidanceEnabled(false);
      }
      await tester.pump();
      expect(spoken, isEmpty);
      await tester.tap(find.bySemanticsLabel('Standort'));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Starten'));
      if (scenario == 'spoken') {
        // A second tap before the next frame must not duplicate start speech.
        await tester.tap(find.bySemanticsLabel('Starten'));
      }
      await tester.pump();
      await tester.pump();
      if (scenario == 'permission enables speech') {
        expect(spoken, isEmpty);
        expect(find.text('Navigations-Mitteilungen erlauben?'), findsOneWidget);
        // Background tracking must not wait for the dialog or a later frame:
        // a rider may lock the phone right after Start. Cancelling the old
        // stream completes in the root zone, outside fake async time.
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
        expect(find.text('Navigations-Mitteilungen erlauben?'), findsOneWidget);
        expect(
            (geolocator.requestedSettings.last as geo.AndroidSettings)
                .foregroundNotificationConfig,
            isNotNull);
        await tester.tap(find.text('Weiter'));
        await tester.pump();
        await tester.pump();
      }
      expect(model.navigationActive, isTrue);
      if (scenario == 'muted') {
        expect(spoken, isEmpty);
      } else if (scenario == 'map-only') {
        expect(spoken, [
          'F\u00fcr diese Route sind keine Abbiegeansagen verf\u00fcgbar. Bitte Karte beachten.'
        ]);
      } else {
        expect(spoken, [
          'In 100 Metern rechts abbiegen in Laimer Straße, danach links abbiegen.'
        ]);
      }
      await tester.pump();
      expect(spoken.length, scenario == 'muted' ? 0 : 1);
      if (scenario == 'speech failure') {
        failSpeech = false;
        await tester.tap(find.bySemanticsLabel('Sprachansagen ausschalten'));
        await tester.pump();
        await tester.tap(find.bySemanticsLabel('Sprachansagen einschalten'));
        await tester.pump();
        expect(spoken.last,
            'In 100 Metern rechts abbiegen, in Laimer Stra\u00dfe.');
        expect(model.navigationActive, isTrue);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
    });
  }

  testWidgets('touching the real map keeps guidance active; only close pauses',
      (tester) async {
    stubWakelock();
    final originalSettings = settingsStore;
    settingsStore = _SettingsStore();
    addTearDown(() => settingsStore = originalSettings);
    final originalMapFactory = MapLibrePlatform.createInstance;
    MapLibrePlatform.createInstance = () => _LayoutMapPlatform();
    addTearDown(() => MapLibrePlatform.createInstance = originalMapFactory);
    const ttsChannel = MethodChannel('flutter_tts');
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(ttsChannel, (_) async => 1);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(ttsChannel, null));
    await tester
        .runAsync(() => rootBundle.loadString(kOpenFreeMapLibertyStyleAsset));
    await tester.pumpWidget(const MaterialApp(
      home: MapScreen(startupInteractionsEnabled: false),
    ));
    await tester.runAsync(() async {
      await rootBundle.loadString(kOpenFreeMapLibertyStyleAsset);
      await settingsStore.load();
    });
    await tester.pump();
    final model =
        tester.element(find.byType(MapLibreMap)).read<MapScreenViewModel>();
    model
      ..destination = Place('Ziel', const latlong.LatLng(48.15, 11.57))
      ..route = MapRoute(
        CycleRoute(
            const [latlong.LatLng(48.14, 11.57), latlong.LatLng(48.15, 11.57)],
            1000,
            300),
        MapRouteState.SHOWN,
      )
      ..locationState = LocationState.FOLLOW_AND_ROTATE_MAP;
    await model.startNavigation();
    await tester.pump();
    await tester.pump(); // Apply the measured guidance height.
    final guidance = find.byWidgetPredicate(
        (widget) => widget is MapNavigationHeaderBar && widget.guidanceOnly);
    final attributionButton = find.byTooltip('Kartenquellen');
    expect(tester.getRect(attributionButton).top,
        greaterThan(tester.getRect(guidance).bottom));
    await tester.tap(attributionButton);
    await tester.pump();
    expect(tester.getRect(find.byType(MapAttribution)).top,
        greaterThan(tester.getRect(guidance).bottom));
    expect(tester.getRect(attributionButton).top,
        greaterThan(tester.getRect(guidance).bottom));
    await tester.tap(attributionButton);
    await tester.pump();
    final map = find.byType(MapLibreMap);
    final gesture = await tester
        .startGesture(tester.getTopLeft(map) + const Offset(25, 180));
    await gesture.moveBy(const Offset(60, 30));
    await tester.pump();
    expect(model.locationState, LocationState.DISPLAY);
    expect(model.navigationActive, isTrue);
    expect(find.text('Pause'), findsNothing);
    expect(find.bySemanticsLabel('Fortsetzen'), findsNothing);
    expect(find.bySemanticsLabel('Route neu berechnen'), findsOneWidget);
    await gesture.up();
    await tester.pump();
    expect(model.navigationActive, isTrue);
    await tester.tap(find.bySemanticsLabel('Navigation pausieren'));
    await tester.pump();
    expect(model.navigationPaused, isTrue);
    await tester.pump();
    expect(tester.getRect(attributionButton).top,
        greaterThan(tester.getRect(guidance).bottom));
    expect(find.text('Pause'), findsOneWidget);
    expect(find.bySemanticsLabel('Fortsetzen'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('keyboard animation preserves map size and moves only controls',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final originalSettings = settingsStore;
    settingsStore = _SettingsStore();
    addTearDown(() => settingsStore = originalSettings);
    final originalMapFactory = MapLibrePlatform.createInstance;
    var mapsCreated = 0;
    MapLibrePlatform.createInstance = () {
      mapsCreated++;
      return _LayoutMapPlatform();
    };
    addTearDown(() => MapLibrePlatform.createInstance = originalMapFactory);
    const ttsChannel = MethodChannel('flutter_tts');
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(ttsChannel, (_) async => 1);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(ttsChannel, null));
    // Cache the asynchronous asset before advancing layout frames.
    await tester
        .runAsync(() => rootBundle.loadString(kOpenFreeMapLibertyStyleAsset));

    await tester.pumpWidget(const MaterialApp(
      home: MapScreen(startupInteractionsEnabled: false),
    ));
    await tester.runAsync(() async {
      await rootBundle.loadString(kOpenFreeMapLibertyStyleAsset);
      await settingsStore.load();
    });
    await tester.pump();
    expect(find.byType(MapLibreMap), findsOneWidget);

    for (final keyboardHeight in [0.0, 40.0, 300.0, 190.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: keyboardHeight);
      await tester.pump();
      expect(tester.getSize(find.byType(MapLibreMap)), const Size(400, 800));
      expect(mapsCreated, 1);
      final controls = find.byWidgetPredicate(
          (widget) => widget is Positioned && widget.child is SafeArea);
      expect(controls, findsOneWidget);
      final safeArea = tester.widget<Positioned>(controls).child;
      expect(tester.getSize(find.byWidget(safeArea)),
          Size(400, 800 - keyboardHeight));
      expect(tester.takeException(), isNull);
    }

    await tester.pumpWidget(const SizedBox.shrink());
    // Let the deferred initial-load task observe the disposed model.
    await tester.pump(const Duration(milliseconds: 1));
  });
}
