// Addresses and coordinates opened from other Android apps (#337).
import 'dart:math' show Point;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as map show LatLng;
import 'package:maplibre_gl/maplibre_gl.dart' show MapLibreMap;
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
import 'package:provider/provider.dart';

import '../../support/wakelock_stub.dart';

class _Settings extends SettingsStore {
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

void main() {
  late MapScreenViewModel model;

  Future<void> show(WidgetTester tester, {required bool enabled}) async {
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => AppThemeController(),
      child: MaterialApp(
          home: MapScreen(
        startupInteractionsEnabled: enabled,
        createViewModel: () => model = MapScreenViewModel(
            store: _Settings(), munichwaysApi: _RatingsApi()),
      )),
    ));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openLink(WidgetTester tester, String link) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'com.llfbandit.app_links/events',
        const StandardMethodCodec().encodeSuccessEnvelope(link),
        (_) {});
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  ScaffoldMessengerState mapMessenger(WidgetTester tester) =>
      ScaffoldMessenger.of(tester.element(find.byType(MapLibreMap).first));

  testWidgets('waits for the first-run notice, then asks during navigation',
      (tester) async {
    stubWakelock();
    final oldSettings = settingsStore;
    settingsStore = _Settings();
    addTearDown(() => settingsStore = oldSettings);
    final messenger = tester.binding.defaultBinaryMessenger;
    for (final name in ['com.llfbandit.app_links/events', 'flutter_tts']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => 1);
      addTearDown(
          () => messenger.setMockMethodCallHandler(MethodChannel(name), null));
    }

    await show(tester, enabled: false);
    await openLink(tester, 'geo:0,0?q=48.137,11.575(Marienplatz)');
    expect(model.destination, isNull);

    await show(tester, enabled: true);
    expect(model.destination?.displayName, 'Marienplatz');
    expect(model.destination?.latLng, const LatLng(48.137, 11.575));
    // The route is only shown; navigation needs an explicit start.
    expect(model.navigationStarted, isFalse);

    Future<void> navigate() async {
      model
        ..destination = Place('Ziel', const LatLng(48.15, 11.57))
        ..route = MapRoute(
            CycleRoute(
                const [LatLng(48.14, 11.57), LatLng(48.15, 11.57)], 1000, 300),
            MapRouteState.SHOWN)
        ..locationState = LocationState.FOLLOW_AND_ROTATE_MAP;
      await model.startNavigation();
      await tester.pump();
      expect(model.navigationStarted, isTrue);
    }

    await navigate();
    await openLink(tester, 'geo:48.2,11.6');
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(model.destination?.displayName, 'Ziel');
    await tester.tap(find.text('Weiter navigieren'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(model.navigationStarted, isTrue);
    expect(model.destination?.displayName, 'Ziel');

    // A second link replaces the open question of the first.
    await openLink(tester, 'geo:48.3,11.6');
    await openLink(tester, 'geo:48.4,11.6');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('Ersetzen'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(model.navigationStarted, isFalse);
    expect(model.destination?.latLng, const LatLng(48.4, 11.6));

    await openLink(tester, 'geo:0,0');
    expect(find.text('Der Link enthält keine Adresse.'), findsOneWidget);
    expect(model.destination?.latLng, const LatLng(48.4, 11.6));

    // These hints need the messenger of the map, not one above it.
    mapMessenger(tester).clearSnackBars();
    await tester.pump(const Duration(seconds: 1));
    // HTTP requests fail in widget tests.
    await openLink(tester, 'https://radlnavi.munichways.de/r/${'a' * 32}');
    expect(
        find.text('Route konnte nicht geöffnet werden. '
            'Bitte erneut importieren.'),
        findsOneWidget);
    mapMessenger(tester).clearSnackBars();
    await tester.pump(const Duration(seconds: 1));

    model.route = MapRoute(
        CycleRoute(
            const [LatLng(48.14, 11.57), LatLng(48.15, 11.57)], 1000, 300),
        MapRouteState.SHOWN);
    tester.widget<MapLibreMap>(find.byType(MapLibreMap).first).onMapLongClick!(
        const Point(200, 300), const map.LatLng(48.145, 11.57));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.textContaining('Zwischenziel').first);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(model.waypoints.single.latLng.latitude, closeTo(48.145, 1e-6));
    expect(model.waypoints.single.latLng.longitude, closeTo(11.57, 1e-6));
    expect(find.text('Zwischenziel hinzugefügt.'), findsOneWidget);

    expect(find.byType(MapLibreMap), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
  });
}
