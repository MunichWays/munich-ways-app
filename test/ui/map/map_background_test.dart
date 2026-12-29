import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'dart:ui' show Tristate;
import 'package:flutter_test/flutter_test.dart';
import 'package:munich_ways/api/settings_store.dart';
import 'package:munich_ways/model/map_background.dart';
import 'package:munich_ways/ui/map/aerial_map_style.dart';
import 'package:munich_ways/ui/map/bavaria_outline.dart';
import 'package:munich_ways/ui/map/cycling_rating_map_style.dart';
import 'package:munich_ways/ui/map/dark_map_style.dart';
import 'package:munich_ways/ui/map/map_attribution.dart';
import 'package:munich_ways/ui/map/map_overlay/bikenet_selection_sheet.dart';
import 'package:munich_ways/ui/map/map_overlay/map_side_action_buttons.dart';
import 'package:munich_ways/ui/map/map_screen_model.dart';
import 'package:munich_ways/ui/map/vector_basemap_constants.dart';

void main() {
  for (final side in MapSidePanelEdge.values) {
    testWidgets('map and zoom buttons stay on screen in landscape on $side',
        (tester) async {
      tester.view.physicalSize = const Size(640, 360);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final model = MapScreenViewModel(
          store: MemoryMapSettings(), setScreenAwake: (_) async {});
      final bearing = ValueNotifier<double>(0);
      final idle = ValueNotifier<int>(0);
      addTearDown(() {
        model.dispose();
        bearing.dispose();
        idle.dispose();
      });
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Stack(children: [
        MapSideActionButtons(
            model: model,
            mapController: null,
            mapBearingDegrees: bearing,
            compassIdleTick: idle,
            additionalBottomOffset: 80,
            onNorthUp: () async {},
            queryMapBearingDegrees: () async => 0,
            onPressLocation: () {}),
      ]))));
      model.setSidePanelEdge(side);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Stack(children: [
        MapSideActionButtons(
            model: model,
            mapController: null,
            mapBearingDegrees: bearing,
            compassIdleTick: idle,
            additionalBottomOffset: 80,
            onNorthUp: () async {},
            queryMapBearingDegrees: () async => 0,
            onPressLocation: () {}),
      ]))));
      for (final label in [
        'Karte auswählen',
        'Vergrößern',
        'Verkleinern',
        'Standort'
      ]) {
        final rect = tester.getRect(find.byTooltip(label));
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.bottom, lessThanOrEqualTo(360));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(640));
      }
      final zoomOut = tester.getRect(find.byTooltip('Verkleinern'));
      final maps = tester.getRect(find.byTooltip('Karte auswählen'));
      expect(maps.top, greaterThan(zoomOut.bottom));
      expect(maps.center.dx, zoomOut.center.dx);
      expect(tester.takeException(), isNull);
    });
  }

  final bundledStyle = File(kOpenFreeMapLibertyStyleAsset).readAsStringSync();
  for (final dark in [false, true]) {
    test(
        'aerial style retains standard fallback and label/overlay anchor, dark=$dark',
        () {
      final base = dark
          ? createDarkMapStyle(bundledStyle)
          : createCyclingMapStyle(bundledStyle);
      final style =
          jsonDecode(createAerialMapStyle(base)) as Map<String, dynamic>;
      final sources = style['sources'] as Map<String, dynamic>;
      expect(sources['openmaptiles'],
          (jsonDecode(base) as Map)['sources']['openmaptiles']);
      expect(sources['bavaria-aerial']['maxzoom'], 19);
      expect(sources['bavaria-aerial']['tileSize'], 256);
      expect(sources['bavaria-aerial']['bounds'], hasLength(4));
      final layers = (style['layers'] as List).cast<Map<String, dynamic>>();
      final rasterIndex =
          layers.indexWhere((layer) => layer['id'] == 'bavaria-aerial');
      final labelIndex = layers.indexWhere(
          (layer) => layer['id'] == kOpenFreeMapBasemapOverlayBelowLayerId);
      expect(rasterIndex, labelIndex - 1);
      expect(layers[rasterIndex]['type'], 'raster');
      expect(
          layers.singleWhere((layer) => layer['id'] == 'road_label')['paint']
              ['text-halo-width'],
          1.5);
      expect(
          layers.map((layer) => layer['id']).toSet(), hasLength(layers.length));
    });
  }

  test('the rating tiles use the versioned URL', () {
    // A URL per file version: MapLibre Native keeps a stale PMTiles header
    // per URL (maplibre-native #4786).
    const url = '$kRadlNaviRatingTilesUrl?v=abc';
    final style = jsonDecode(createCyclingRatingMapStyle(
      createCyclingMapStyle(bundledStyle),
      dark: false,
      tilesUrl: url,
    )) as Map<String, dynamic>;
    expect(
      (style['sources'] as Map)[kRadlNaviRatingSourceId]['url'],
      'pmtiles://$url',
    );
  });

  for (final dark in [false, true]) {
    test('cycling map rates streets below buildings and labels, dark=$dark',
        () {
      final base = dark
          ? createDarkMapStyle(bundledStyle)
          : createCyclingMapStyle(bundledStyle);
      final style = jsonDecode(createCyclingRatingMapStyle(base, dark: dark))
          as Map<String, dynamic>;
      // The base sources stay; the RadlNavi rating tiles are added (#320).
      expect(style['sources'], {
        ...(jsonDecode(base) as Map)['sources'] as Map,
        kRadlNaviRatingSourceId: {
          'type': 'vector',
          'url': 'pmtiles://https://storage.googleapis.com/'
              'munichways-radlnavi-prod-tiles/cycling-rating.pmtiles',
        },
      });
      final layers = (style['layers'] as List).cast<Map<String, dynamic>>();
      int index(String id) => layers.indexWhere((layer) => layer['id'] == id);
      final stress = layers[index(kCyclingRatingStressLayerId)];
      final acceptable = layers[index(kCyclingRatingAcceptableLayerId)];
      final quiet = layers[index(kCyclingRatingComfortLayerId)];
      // Stage 1 (outside Bavaria), then the tiles: black, red, yellow, green
      // on top, all below buildings and labels.
      expect(
          [
            kCyclingRatingStressLayerId,
            kCyclingRatingAcceptableLayerId,
            kCyclingRatingComfortLayerId,
            kRadlNaviRatingGapLayerId,
            kRadlNaviRatingStressLayerId,
            kRadlNaviRatingAcceptableLayerId,
            kRadlNaviRatingComfortLayerId,
          ].map(index),
          List.generate(7, (i) => index('building') - 7 + i));
      final tiles = {
        for (final (id, rating) in [
          (kRadlNaviRatingGapLayerId, -2),
          (kRadlNaviRatingStressLayerId, -1),
          (kRadlNaviRatingAcceptableLayerId, 1),
          (kRadlNaviRatingComfortLayerId, 2),
        ])
          rating: layers[index(id)],
      };
      for (final MapEntry(key: rating, value: layer) in tiles.entries) {
        expect(layer['source'], kRadlNaviRatingSourceId);
        expect(layer['source-layer'], 'cycling_rating');
        // The tiles thin out long stretches themselves when zoomed out.
        expect(layer['minzoom'], isNull);
        expect(layer['filter'], [
          '==',
          ['get', 'rating'],
          rating,
        ]);
        expect(
            layer['paint']['line-dasharray'], rating < 0 ? isNotNull : isNull);
        final width = layer['paint']['line-width'] as List;
        expect(width.sublist(3), [11, 1.2, 14, 2.0, 17, 3.2, 20, 4.5]);
      }
      expect(tiles[2]!['paint']['line-color'], dark ? '#27f5a5' : '#298a63');
      expect(tiles[1]!['paint']['line-color'], dark ? '#ffd000' : '#e6b800');
      expect(tiles[-1]!['paint']['line-color'], dark ? '#ff6659' : '#f44336');
      expect(tiles[-2]!['paint']['line-color'], dark ? '#b0b0b0' : '#4d4d4d');
      // Stage 1 only outside the area of the tiles.
      final outsideBavaria = jsonEncode([
        '!',
        ['within', kBavariaOutline],
      ]);
      for (final layer in [quiet, acceptable, stress]) {
        expect((layer['filter'] as List).map(jsonEncode),
            contains(outsideBavaria));
      }
      final ring = (kBavariaOutline['coordinates'] as List).single as List;
      expect(ring.first, ring.last);
      expect(ring, hasLength(358));
      expect(index('bridge_motorway'),
          lessThan(index(kCyclingRatingStressLayerId)));
      // Zooming out, red goes first and green last (no car perspective).
      expect(quiet['minzoom'], isNull);
      // One zoom step each, from where the tiles contain paths (13).
      expect(acceptable['minzoom'], 13);
      expect(stress['minzoom'], 14);
      expect(index(kOpenFreeMapBasemapOverlayBelowLayerId),
          greaterThan(index('building')));
      for (final layer in [quiet, acceptable, stress]) {
        expect(layer['source'], 'openmaptiles');
        expect(layer['source-layer'], 'transportation');
        final width = layer['paint']['line-width'] as List;
        // Never wider than the MunichWays network casing, which covers it.
        expect(width.sublist(3), [11, 1.2, 14, 2.0, 17, 3.2, 20, 4.5]);
      }
      expect(stress['paint']['line-dasharray'], isNotNull);
      expect(quiet['paint']['line-dasharray'], isNull);
      expect(quiet['paint']['line-color'], dark ? '#27f5a5' : '#298a63');
      expect(acceptable['paint']['line-color'], dark ? '#ffd000' : '#e6b800');
      String? rating(Map<String, Object> properties) {
        final matches = [
          for (final (name, layer) in [
            ('green', quiet),
            ('yellow', acceptable),
            ('red', stress),
          ])
            if (_evaluate(layer['filter'], properties) == true) name,
        ];
        expect(matches.length, lessThanOrEqualTo(1), reason: '$properties');
        return matches.firstOrNull;
      }

      const cycleway = {'class': 'path', 'subclass': 'cycleway'};
      expect(rating(cycleway), 'green');
      expect(rating({...cycleway, 'surface': 'unpaved'}), 'yellow');
      expect(
          rating({
            'class': 'path',
            'subclass': 'path',
            'bicycle': 'designated',
          }),
          'green');
      // One-way cycle paths are sidepaths: the street beside them is rated.
      expect(rating({...cycleway, 'oneway': 1}), isNull);
      expect(
          rating({
            'class': 'path',
            'subclass': 'path',
            'bicycle': 'designated',
            'oneway': -1,
          }),
          isNull);
      expect(rating({'class': 'path', 'subclass': 'footway'}), isNull);
      expect(rating({'class': 'path', 'subclass': 'steps', 'bicycle': 'yes'}),
          isNull);
      expect(rating({'class': 'track'}), 'green');
      expect(rating({'class': 'minor'}), 'yellow');
      expect(rating({'class': 'minor', 'surface': 'unpaved'}), 'red');
      expect(rating({'class': 'service'}), 'yellow');
      expect(rating({'class': 'service', 'service': 'parking_aisle'}), isNull);
      expect(rating({'class': 'secondary'}), 'red');
      // A main road with cycle tracks stays red, also when closed to bikes;
      // a tunnel closed to bikes stays grey.
      expect(rating({'class': 'primary', 'bicycle': 'use_sidepath'}), 'red');
      expect(rating({'class': 'primary', 'bicycle': 'no'}), 'red');
      expect(
          rating({'class': 'tertiary', 'bicycle': 'no', 'brunnel': 'bridge'}),
          'red');
      expect(rating({'class': 'primary', 'bicycle': 'no', 'brunnel': 'tunnel'}),
          isNull);
      expect(rating({'class': 'primary', 'brunnel': 'tunnel'}), 'red');
      expect(rating({'class': 'primary', 'bicycle': 'dismount'}), isNull);
      expect(rating({'class': 'minor', 'bicycle': 'no'}), isNull);
      expect(rating({...cycleway, 'bicycle': 'no'}), isNull);
      expect(rating({'class': 'minor', 'access': 'no'}), isNull);
      expect(rating({'class': 'minor', 'access': 'no', 'bicycle': 'yes'}),
          'yellow');
      expect(rating({'class': 'trunk'}), isNull);
      expect(rating({'class': 'motorway'}), isNull);
      for (final layer in layers) {
        final id = layer['id'] as String;
        if (id.endsWith('_minor_street') ||
            id.endsWith('_paved_cycle') ||
            id.endsWith('_paved_track')) {
          expect(layer['layout']['visibility'], 'none', reason: id);
        }
      }
      expect(
          layers.map((layer) => layer['id']).toSet(), hasLength(layers.length));
    });
  }

  testWidgets('the cycling map is the default card with a short legend (#315)',
      (tester) async {
    final store = MemoryMapSettings();
    final model =
        MapScreenViewModel(store: store, setScreenAwake: (_) async {});
    addTearDown(model.dispose);
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: BikenetSelectionSheet(model: model))));
    await tester.pumpAndSettle();
    expect(find.text('Standard'), findsNothing);
    expect(find.text('Luftbild Bayern'), findsOneWidget);
    expect(model.mapBackground, MapBackground.cyclingRating);
    expect(find.textContaining('Radkarte:'), findsOneWidget);
    expect(find.textContaining('Lücke im Radnetz'), findsOneWidget);
    expect(find.text('So rechnet die MunichWays Formel'), findsOneWidget);
    await tester.tap(find.text('OSM'));
    await tester.pumpAndSettle();
    expect(model.mapBackground, MapBackground.osm);
    expect(find.textContaining('Radkarte:'), findsNothing);
    await tester.tap(find.text('Radkarte'));
    await tester.pumpAndSettle();
    expect(model.mapBackground, MapBackground.cyclingRating);
    expect(find.textContaining('Radkarte:'), findsOneWidget);
    expect(
        tester
            .getSemantics(find.bySemanticsLabel('Radkarte'))
            .flagsCollection
            .isSelected,
        Tristate.isTrue);
    await tester.pump();
    expect(store.data.mapBackground, MapBackground.cyclingRating);
    expect(tester.takeException(), isNull);
  });

  test('navigation locks background while riding and permits changes in pause',
      () async {
    final store = MemoryMapSettings();
    final model =
        MapScreenViewModel(store: store, setScreenAwake: (_) async {});
    addTearDown(model.dispose);
    await Future<void>.delayed(Duration.zero);
    model.setMapBackground(MapBackground.aerial);
    model.toggleGesamtnetzVisible();
    model.setShowMapButton(false);
    model.locationState = LocationState.FOLLOW_AND_ROTATE_MAP;
    expect(await model.startNavigation(), isTrue);
    expect(model.canChangeMapBackground, isFalse);
    model.setMapBackground(MapBackground.cyclingRating);
    expect(model.mapBackground, MapBackground.aerial);
    model.pauseNavigation();
    expect(model.canChangeMapBackground, isTrue);
    model.setMapBackground(MapBackground.cyclingRating);
    expect(model.mapBackground, MapBackground.cyclingRating);
    await Future<void>.delayed(Duration.zero);
    expect(store.data.mapBackground, MapBackground.cyclingRating);
    expect(model.navigationPaused, isTrue);
    model.locationState = LocationState.FOLLOW_AND_ROTATE_MAP;
    await model.startNavigation();
    model.setMapBackground(MapBackground.aerial);
    expect(model.mapBackground, MapBackground.cyclingRating);
    model.locationState = LocationState.NOT_AVAILABLE;
    expect(model.canChangeMapBackground, isFalse);
    model.clearDestination();
    expect(model.canChangeMapBackground, isTrue);
    model.setMapBackground(MapBackground.cyclingRating);
    await Future<void>.delayed(Duration.zero);
    expect(store.data.mapBackground, MapBackground.cyclingRating);
    expect(store.data.showMapButton, isFalse);
    expect(store.data.gesamtnetzVisible, isFalse);
  });

  test(
      '3D preference restores without tilting and early edits beat late storage',
      () async {
    final store = _DelayedSettings();
    final model =
        MapScreenViewModel(store: store, setScreenAwake: (_) async {});
    addTearDown(model.dispose);
    expect(model.map3dEnabled, isTrue);
    expect(model.mapInspectionTilt, 0);
    model.setMap3dEnabled(false);
    model.setMap3dEnabled(true);
    store.loaded.complete(SettingsData.defaults.copyWith(map3dEnabled: false));
    await Future<void>.delayed(Duration.zero);
    expect(model.map3dEnabled, isTrue);
    expect(model.mapInspectionTilt, 50);
    expect(store.data.map3dEnabled, isTrue);
    final restored = MapScreenViewModel(
        store: MemoryMapSettings(store.data), setScreenAwake: (_) async {});
    addTearDown(restored.dispose);
    await Future<void>.delayed(Duration.zero);
    expect(restored.map3dEnabled, isTrue);
    expect(restored.mapInspectionTilt, 0);
  });

  test('failed navigation start unlocks selection for retry', () async {
    final model = _PendingStartModel();
    addTearDown(model.dispose);
    await Future<void>.delayed(Duration.zero);
    final start = model.startNavigation();
    expect(model.navigationStartPending, isTrue);
    model.setMapBackground(MapBackground.aerial);
    expect(model.mapBackground, MapBackground.cyclingRating);
    model.permission.complete();
    expect(await start, isFalse);
    expect(model.canChangeMapBackground, isTrue);
    model.setMapBackground(MapBackground.aerial);
    expect(model.mapBackground, MapBackground.aerial);
  });

  test('late saved background cannot change an already running navigation',
      () async {
    final store = _DelayedSettings();
    final model = MapScreenViewModel(store: store, setScreenAwake: (_) async {})
      ..locationState = LocationState.FOLLOW_AND_ROTATE_MAP;
    addTearDown(model.dispose);
    await model.startNavigation();
    store.loaded.complete(
        SettingsData.defaults.copyWith(mapBackground: MapBackground.aerial));
    await Future<void>.delayed(Duration.zero);
    expect(model.mapBackground, MapBackground.cyclingRating);
    expect(model.navigationStarted, isTrue);
  });

  test('local selection wins over a late settings read', () async {
    final store = _DelayedSettings();
    final model =
        MapScreenViewModel(store: store, setScreenAwake: (_) async {});
    addTearDown(model.dispose);
    model.setMapBackground(MapBackground.aerial);
    model.setShowZoomButtons(false);
    model.setSidePanelEdge(MapSidePanelEdge.left);
    store.loaded.complete(SettingsData.defaults.copyWith(
      radlvorrangnetzVisible: false,
      gesamtnetzVisible: false,
      showMapButton: false,
    ));
    await Future<void>.delayed(Duration.zero);
    expect(model.mapBackground, MapBackground.aerial);
    expect(model.isRadlvorrangnetzVisible, isFalse);
    expect(model.isGesamtnetzVisible, isFalse);
    expect(model.showMapButton, isFalse);
    expect(store.data.mapBackground, MapBackground.aerial);
    expect(store.data.radlvorrangnetzVisible, isFalse);
    expect(store.data.gesamtnetzVisible, isFalse);
    expect(model.showZoomButtons, isFalse);
    expect(store.data.showZoomButtons, isFalse);
    expect(model.sidePanelEdge, MapSidePanelEdge.left);
    expect(store.data.sidePanelEdgeName, 'left');
  });

  testWidgets(
      'map button works without zoom buttons; sheet closes and choice stays at navigation start',
      (tester) async {
    final store = MemoryMapSettings();
    final model =
        MapScreenViewModel(store: store, setScreenAwake: (_) async {});
    final bearing = ValueNotifier<double>(0);
    final idle = ValueNotifier<int>(0);
    addTearDown(() {
      model.dispose();
      bearing.dispose();
      idle.dispose();
    });
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AnimatedBuilder(
      animation: model,
      builder: (context, _) => Stack(children: [
        MapSideActionButtons(
          model: model,
          mapController: null,
          mapBearingDegrees: bearing,
          compassIdleTick: idle,
          onNorthUp: () async {},
          queryMapBearingDegrees: () async => 0,
          onPressLocation: () {},
        )
      ]),
    ))));
    await tester.pump();
    model.setShowZoomButtons(false);
    await tester.pump();
    expect(find.byTooltip('Vergrößern'), findsNothing);
    await tester.tap(find.byTooltip('Karte auswählen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Luftbild Bayern'));
    await tester.pumpAndSettle();
    expect(model.mapBackground, MapBackground.aerial);
    expect(find.textContaining('Copernicus'), findsNothing);
    expect(find.textContaining('Wähle die Karte'), findsNothing);
    expect(
        tester
            .getSemantics(find.bySemanticsLabel('Luftbild Bayern'))
            .flagsCollection
            .isSelected,
        Tristate.isTrue);
    await tester.tap(find.text('Weitere Strecken'));
    await tester.pumpAndSettle();
    expect(model.isGesamtnetzVisible, isFalse);
    model.locationState = LocationState.FOLLOW_AND_ROTATE_MAP;
    await model.startNavigation();
    await tester.pumpAndSettle();
    expect(find.byType(BikenetSelectionSheet), findsNothing);
    expect(find.byTooltip('Karte auswählen'), findsNothing);
    expect(model.mapBackground, MapBackground.aerial);
    // The menu and any other caller use the same guarded entry point.
    await showMapLayersSheet(tester.element(find.byType(Scaffold)), model);
    await tester.pumpAndSettle();
    expect(find.byType(BikenetSelectionSheet), findsNothing);
    model.pauseNavigation();
    await tester.pump();
    expect(find.byTooltip('Karte auswählen'), findsOneWidget);
    model.clearDestination();
    await tester.pump();
    expect(find.byTooltip('Karte auswählen'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('map choices and network switches fit large text and landscape',
      (tester) async {
    tester.view.physicalSize = const Size(640, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final model = MapScreenViewModel(
        store: MemoryMapSettings(), setScreenAwake: (_) async {});
    addTearDown(model.dispose);
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: MediaQuery(
          data: const MediaQueryData(
              size: Size(640, 360), textScaler: TextScaler.linear(2)),
          child: Scaffold(body: BikenetSelectionSheet(model: model)),
        )));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Weitere Strecken'));
    await tester.tap(find.text('Weitere Strecken'));
    await tester.pumpAndSettle();
    expect(model.isGesamtnetzVisible, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('aerial sources stay hidden when attribution details are closed',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: Align(
      alignment: Alignment.topLeft,
      child: MapAttribution(
          expanded: false, inline: true, background: MapBackground.aerial),
    ))));
    expect(find.textContaining('Copernicus Sentinel-2'), findsNothing);
    expect(find.textContaining('OpenStreetMap'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class MemoryMapSettings extends SettingsStore {
  @override
  Future<void> saveMap3dEnabled(bool enabled) async {
    data = data.copyWith(map3dEnabled: enabled);
  }

  MemoryMapSettings([this.data = SettingsData.defaults]);
  SettingsData data;

  @override
  Future<SettingsData> load() async => data;

  @override
  Future<void> saveMapSettings(
      {required bool showZoomButtons,
      required String sidePanelEdgeName,
      MapBackground? mapBackground,
      bool? showMapButton,
      bool? radlvorrangnetzVisible,
      bool? gesamtnetzVisible}) async {
    data = data.copyWith(
        showZoomButtons: showZoomButtons,
        sidePanelEdgeName: sidePanelEdgeName,
        mapBackground: mapBackground,
        showMapButton: showMapButton,
        radlvorrangnetzVisible: radlvorrangnetzVisible,
        gesamtnetzVisible: gesamtnetzVisible);
  }
}

class _PendingStartModel extends MapScreenViewModel {
  _PendingStartModel()
      : super(store: MemoryMapSettings(), setScreenAwake: (_) async {});
  final permission = Completer<void>();
  @override
  Future<void> onPressLocationBtn(
          {bool permissionCheck = true, bool followLocation = true}) =>
      permission.future;
}

class _DelayedSettings extends MemoryMapSettings {
  final loaded = Completer<SettingsData>();
  @override
  Future<SettingsData> load() => loaded.future;
}

/// Evaluates the subset of MapLibre expressions the rating filters use, for a
/// line feature with [properties].
Object? _evaluate(Object? expression, Map<String, Object> properties) {
  if (expression is! List) return expression;
  final args = expression.skip(1).toList();
  return switch (expression.first) {
    'all' => args.every((arg) => _evaluate(arg, properties) == true),
    'any' => args.any((arg) => _evaluate(arg, properties) == true),
    '!' => _evaluate(args[0], properties) != true,
    '==' => _evaluate(args[0], properties) == _evaluate(args[1], properties),
    '!=' => _evaluate(args[0], properties) != _evaluate(args[1], properties),
    'get' => properties[args[0]],
    'geometry-type' => 'LineString',
    // Stage-1 rules are evaluated for a way outside Bavaria.
    'within' => false,
    'to-string' => '${_evaluate(args[0], properties) ?? ''}',
    'match' => _match(args, properties),
    _ => throw UnsupportedError('${expression.first}'),
  };
}

Object? _match(List<Object?> args, Map<String, Object> properties) {
  final input = _evaluate(args[0], properties);
  for (var i = 1; i + 1 < args.length; i += 2) {
    final labels = args[i];
    if (labels is List ? labels.contains(input) : labels == input) {
      return _evaluate(args[i + 1], properties);
    }
  }
  return _evaluate(args.last, properties);
}
