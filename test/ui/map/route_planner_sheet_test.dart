import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/api/settings_store.dart';
import 'package:munich_ways/api/saved_routes_store.dart';
import 'package:munich_ways/localization/app_localizations.dart';
import 'package:munich_ways/model/place.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/model/saved_route.dart';
import 'package:munich_ways/ui/map/map_route_state.dart';
import 'package:munich_ways/ui/map/map_screen_model.dart';
import 'package:munich_ways/ui/map/route_planner_sheet.dart';
import 'package:munich_ways/ui/map/route_point_badge.dart';
import 'package:munich_ways/ui/theme.dart';
import 'package:munich_ways/ui/widgets/bottom_sheet.dart';

class _SettingsStore extends SettingsStore {
  @override
  Future<SettingsData> load() async => SettingsData.defaults;
}

class _RoutesStore extends SavedRoutesStore {
  SavedRoute? saved;

  @override
  Future<void> add(SavedRoute route) async => saved = route;
}

class _AccessModel extends MapScreenViewModel {
  _AccessModel() : super(store: _SettingsStore());

  void showRoute(MapRoute value) {
    route = value;
    notifyListeners();
  }
}

void main() {
  for (final keyboard in [false, true]) {
    testWidgets(
        'map selection exits search and planner without overlapping transitions (keyboard: $keyboard)',
        (tester) async {
      final model = MapScreenViewModel(store: _SettingsStore())
        ..destination = Place('Ende', const LatLng(48.3, 11.7));
      addTearDown(model.dispose);
      RoutePlannerMapSelection? selection;
      await tester.pumpWidget(MaterialApp(
          home: Builder(
              builder: (context) => Scaffold(
                    body: TextButton(
                        onPressed: () async {
                          selection = await showRoutePlannerSheet(context,
                              model: model);
                        },
                        child: const Text('Open')),
                  ))));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Zwischenziel hinzufügen'));
      await tester.pumpAndSettle();
      if (keyboard) {
        await tester.showKeyboard(find.byType(TextField).last);
        await tester.pumpAndSettle();
        expect(tester.testTextInput.isVisible, isTrue);
        // Cancelling search must return to the draft, then allow a fresh attempt.
        await tester.tap(find.byTooltip('Schließen').last);
        await tester.pumpAndSettle();
        expect(selection, isNull);
        expect(find.byType(DraggableScrollableSheet), findsOneWidget);
        await tester.tap(find.text('Zwischenziel auswählen'));
        await tester.pumpAndSettle();
        await tester.showKeyboard(find.byType(TextField).last);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Auf Karte wählen'));
      for (var frame = 0; frame < 30; frame++) {
        await tester.pump(const Duration(milliseconds: 20));
        expect(tester.takeException(), isNull);
        // Reveal the map only after both modal surfaces have been removed.
        if (selection != null) {
          expect(find.byType(DraggableScrollableSheet), findsNothing);
        }
      }
      expect(selection?.type, RoutePlannerPointType.stop);
      expect(selection?.stopIndex, 0);
      expect(selection?.destination, model.destination);
      expect(tester.testTextInput.isVisible, isFalse);
    });
  }

  Future<void> openPlanner(
      WidgetTester tester, MapScreenViewModel model, _RoutesStore store,
      {bool english = false, double textScale = 1}) async {
    await tester.pumpWidget(MaterialApp(
        locale: Locale(english ? 'en' : 'de'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!),
        home: Builder(
            builder: (context) => Scaffold(
                  body: TextButton(
                      onPressed: () => showRoutePlannerSheet(context,
                          model: model, routesStore: store),
                      child: const Text('Open')),
                ))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'import header opens source chooser and cancellation preserves the route draft',
      (tester) async {
    final start = Place('Start', const LatLng(48.1, 11.5));
    final stop = Place('Stopp', const LatLng(48.15, 11.55));
    final end = Place('Ziel', const LatLng(48.2, 11.6));
    final model = _AccessModel()
      ..routeStart = start
      ..waypoints.add(stop)
      ..destination = end;
    addTearDown(model.dispose);
    await openPlanner(tester, model, _RoutesStore());
    await tester.tap(find.byTooltip('Route importieren'));
    await tester.pumpAndSettle();
    expect(find.text('Link laden'), findsOneWidget);
    expect(find.text('QR-Code scannen'), findsOneWidget);
    expect(find.text('GPX-Datei auswählen'), findsOneWidget);
    await tester.tap(find.byTooltip('Abbrechen'));
    await tester.pumpAndSettle();
    expect(find.byType(DraggableScrollableSheet), findsOneWidget);
    expect(model.routeStart, start);
    expect(model.waypoints, [stop]);
    expect(model.destination, end);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact header orders matching import, export and save actions',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final model = _AccessModel()
      ..destination = Place('Ende', const LatLng(48.2, 11.6));
    addTearDown(model.dispose);
    await openPlanner(tester, model, _RoutesStore(), textScale: 2);
    expect(find.text('Route'), findsOneWidget);
    expect(find.text('Route importieren'), findsNothing);
    expect(find.text('GPX exportieren'), findsNothing);
    final icons = [
      Icons.file_upload_outlined,
      Icons.file_download_outlined,
      Icons.save_outlined,
    ];
    final buttons = [
      for (final icon in icons) find.widgetWithIcon(IconButton, icon)
    ];
    IconButton button(int index) => tester.widget<IconButton>(buttons[index]);
    for (var index = 0; index < buttons.length; index++) {
      expect(tester.getSize(buttons[index]), const Size.square(48));
      expect(buttons[index].hitTestable(), findsOneWidget);
      for (final states in [
        <WidgetState>{},
        {WidgetState.disabled}
      ]) {
        expect(button(index).style?.foregroundColor?.resolve(states),
            button(2).style?.foregroundColor?.resolve(states));
        expect(button(index).style?.backgroundColor?.resolve(states),
            button(2).style?.backgroundColor?.resolve(states));
      }
      if (index > 0) {
        expect(tester.getRect(buttons[index]).left,
            greaterThan(tester.getRect(buttons[index - 1]).right));
      }
    }
    expect(tester.getRect(find.text('Route')).right,
        lessThanOrEqualTo(tester.getRect(buttons.first).left));
    expect(button(0).onPressed, isNotNull);
    expect(button(1).onPressed, isNull);
    expect(button(2).onPressed, isNotNull);
    model.showRoute(MapRoute(
        CycleRoute(const [LatLng(48.1, 11.5), LatLng(48.2, 11.6)], 1000, 300),
        MapRouteState.SHOWN));
    await tester.pumpAndSettle();
    expect(button(1).onPressed, isNotNull);
    final menu = find.byTooltip('Mehr Optionen').last;
    await tester.ensureVisible(menu);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(button(0).onPressed, isNotNull);
    expect(button(1).onPressed, isNull);
    expect(button(2).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a failed export above the planner sheet', (tester) async {
    final model = _AccessModel()
      ..destination = Place('Ende', const LatLng(48.2, 11.6));
    addTearDown(model.dispose);
    await openPlanner(tester, model, _RoutesStore());
    // Inconsistent stored response data must not fail silently.
    model.showRoute(MapRoute(
        CycleRoute(const [LatLng(48.1, 11.5), LatLng(48.2, 11.6)], 1000, 300,
            transferResponse: const {'code': 'Ok', 'routes': []}),
        MapRouteState.SHOWN));
    await tester.pumpAndSettle();

    await tester
        .tap(find.widgetWithIcon(IconButton, Icons.file_download_outlined));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Export fehlgeschlagen'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Route'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final english in [false, true]) {
    for (final navigating in [false, true]) {
      testWidgets(
          'destination access is secondary planner info ($english, $navigating)',
          (tester) async {
        final model = _AccessModel()
          ..destination = Place('Ziel', const LatLng(48.151, 11.57))
          ..route = MapRoute(
            CycleRoute(
                const [LatLng(48.14, 11.57), LatLng(48.15, 11.57)], 4200, 1200,
                destinationConnector: const [
                  LatLng(48.15, 11.57),
                  LatLng(48.151, 11.57)
                ]),
            MapRouteState.SHOWN,
          );
        addTearDown(model.dispose);
        final semantics = tester.ensureSemantics();
        try {
          if (navigating) {
            model.locationState = LocationState.FOLLOW_AND_ROTATE_MAP;
            await model.startNavigation();
          }
          final original = model.route.route;
          await openPlanner(tester, model, _RoutesStore(),
              english: english, textScale: english ? 2 : 1);
          final info = find.text(
              '${english ? 'Access to destination' : 'Zielzugang'}: 111 m');
          expect(info, findsOneWidget);
          expect(
              find.bySemanticsLabel(RegExp(
                  '${english ? 'Destination' : 'Ziel'}\\. '
                  '${english ? 'Access to destination' : 'Zielzugang'}: 111 m')),
              findsOneWidget);
          final destinationRow =
              find.ancestor(of: info, matching: find.byType(ListTile));
          expect(destinationRow, findsOneWidget);
          final destinationName =
              find.descendant(of: destinationRow, matching: find.text('Ziel'));
          expect(destinationName, findsOneWidget);
          expect(tester.getTopLeft(info).dy,
              greaterThan(tester.getTopLeft(destinationName).dy));
          if (english) {
            expect(
                find.descendant(
                    of: destinationRow, matching: find.text('Destination')),
                findsNothing);
          }
          await tester.ensureVisible(info);
          await tester.pumpAndSettle();
          expect(info.hitTestable(), findsOneWidget);
          expect(model.route.route, same(original));
          expect(model.navigationStarted, navigating);
          expect(tester.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      });
    }
  }

  testWidgets('planner access follows current route and hides after plan edits',
      (tester) async {
    final model = _AccessModel()
      ..destination = Place('Ziel', const LatLng(48.151, 11.57));
    addTearDown(model.dispose);
    final route = CycleRoute(
        const [LatLng(48.14, 11.57), LatLng(48.15, 11.57)], 4200, 1200,
        destinationConnector: const [
          LatLng(48.15, 11.57),
          LatLng(48.151, 11.57)
        ]);
    model.showRoute(MapRoute(route, MapRouteState.SHOWN));
    await openPlanner(tester, model, _RoutesStore());
    expect(find.text('Zielzugang: 111 m'), findsOneWidget);
    final info = find.byKey(const ValueKey('planner-destination-access'));
    for (final state in [MapRouteState.LOADING, MapRouteState.ERROR]) {
      model.showRoute(MapRoute(route, state));
      await tester.pump();
      expect(info, findsNothing);
    }
    route.destinationConnector = const [
      LatLng(48.15, 11.57),
      LatLng(48.152, 11.57)
    ];
    model.showRoute(MapRoute(route, MapRouteState.SHOWN));
    await tester.pumpAndSettle();
    expect(find.text('Zielzugang: 222 m'), findsOneWidget);
    route.destinationConnector = const [];
    model.showRoute(MapRoute(route, MapRouteState.SHOWN));
    await tester.pumpAndSettle();
    expect(info, findsNothing);
    route.destinationConnector = const [
      LatLng(48.15, 11.57),
      LatLng(48.151, 11.57)
    ];
    model.showRoute(MapRoute(route, MapRouteState.SHOWN));
    await tester.pumpAndSettle();
    expect(find.text('Zielzugang: 111 m'), findsOneWidget);
    final destinationMenu = find.byTooltip('Mehr Optionen').last;
    await tester.ensureVisible(destinationMenu);
    await tester.tap(destinationMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(info, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'move menus preserve all selected places and closing discards edits',
      (tester) async {
    final start = Place('Anfang', const LatLng(48.1, 11.5));
    final stop1 = Place('Stopp A', const LatLng(48.2, 11.6));
    final stop2 = Place('Stopp B', const LatLng(48.25, 11.65));
    final end = Place('Ende', const LatLng(48.3, 11.7));
    final model = MapScreenViewModel(store: _SettingsStore())
      ..routeStart = start
      ..waypoints.addAll([stop1, stop2])
      ..destination = end;
    addTearDown(model.dispose);
    final store = _RoutesStore();
    await openPlanner(tester, model, store);

    Future<void> move(String place, String action) async {
      final row =
          find.ancestor(of: find.text(place), matching: find.byType(ListTile));
      final menu =
          find.descendant(of: row, matching: find.byTooltip('Mehr Optionen'));
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }

    Future<void> save() async {
      await tester.tap(find.byTooltip('Route speichern'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
    }

    await move('Stopp A', 'Als Ziel');
    await save();
    expect(store.saved?.start, start);
    expect(store.saved?.stops, [stop2, end]);
    expect(store.saved?.destination, stop1);
    await move('Stopp B', 'Als Start');
    await save();
    expect(store.saved?.start, stop2);
    expect(store.saved?.stops, [start, end]);
    expect(store.saved?.destination, stop1);
    expect(model.routeStart, start);
    expect(model.waypoints, [stop1, stop2]);
    expect(model.destination, end);
    await tester.tap(find.byTooltip('Schließen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final rows = tester.widgetList<ListTile>(find.byType(ListTile)).toList();
    expect(rows.map((row) => (row.title! as Text).data),
        ['Anfang', 'Stopp A', 'Stopp B', 'Ende']);
    const roles = ['Start', 'Zwischenziel 1', 'Zwischenziel 2', 'Ziel'];
    for (var index = 0; index < roles.length; index++) {
      expect(
          find.descendant(
              of: find.byType(ListTile).at(index),
              matching: find.text(roles[index])),
          findsOneWidget);
    }
  });

  testWidgets(
      'implicit GPS start survives stop movement and empty destination can recover',
      (tester) async {
    final stop = Place('Stopp', const LatLng(48.2, 11.6));
    final end = Place('Ende', const LatLng(48.3, 11.7));
    final model = MapScreenViewModel(store: _SettingsStore())
      ..waypoints.add(stop)
      ..destination = end;
    addTearDown(model.dispose);
    final store = _RoutesStore();
    await openPlanner(tester, model, store);
    await tester.tap(find.byTooltip('Mehr Optionen').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    final calculate = find.widgetWithText(FilledButton, 'Route berechnen');
    expect(tester.widget<FilledButton>(calculate).onPressed, isNull);
    final stopRow =
        find.ancestor(of: find.text('Stopp'), matching: find.byType(ListTile));
    await tester.tap(find.descendant(
        of: stopRow, matching: find.byTooltip('Mehr Optionen')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Als Ziel'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(calculate).onPressed, isNotNull);
    expect(find.text('Aktueller Standort'), findsOneWidget);
    await tester.tap(find.byTooltip('Route speichern'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(store.saved?.start, isNull);
    expect(store.saved?.destination, stop);
    expect(store.saved?.stops, isEmpty);
    expect(model.destination, end);
  });

  testWidgets('shows current comfort while navigating and hides it after edit',
      (tester) async {
    final model = MapScreenViewModel(store: _SettingsStore())
      ..destination = Place('Ziel', const LatLng(48.3, 11.7))
      ..route = MapRoute(
        CycleRoute(
          const [],
          4200,
          1200,
          comfort: const RouteComfort(
            index: 78,
            coverage: 82,
            sufficientCoverage: true,
            distribution: RouteComfortDistribution(
              black: 2,
              red: 7,
              yellow: 18,
              green: 68,
              unrated: 5,
            ),
          ),
        ),
        MapRouteState.SHOWN,
      )
      ..locationState = LocationState.FOLLOW_AND_ROTATE_MAP;
    await model.startNavigation();

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => showRoutePlannerSheet(context, model: model),
              child: const Text('Öffnen'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('route-comfort-summary')), findsOneWidget);
    expect(find.text('78/100'), findsOneWidget);
    final calculateRoute = find.text('Route berechnen');
    final comfortSummary = find.byKey(const ValueKey('route-comfort-summary'));
    expect(
      tester.getTopLeft(calculateRoute).dy,
      greaterThan(tester.getBottomLeft(comfortSummary).dy),
    );
    final calculateButton = find
        .ancestor(of: calculateRoute, matching: find.byType(FilledButton))
        .first;
    expect(calculateRoute.hitTestable(), findsOneWidget);
    final closeButton = find.byTooltip('Schließen');
    expect(closeButton.hitTestable(), findsOneWidget);
    expect(tester.getRect(closeButton).right,
        lessThan(tester.getRect(calculateButton).left));
    expect(tester.getCenter(closeButton).dy,
        closeTo(tester.getCenter(calculateButton).dy, 1));

    final scrollViewport = find.byType(SingleChildScrollView).first;
    expect(
      tester.getRect(calculateButton).top,
      greaterThanOrEqualTo(tester.getRect(scrollViewport).bottom),
    );

    final destinationMenu = find.byTooltip('Mehr Optionen').last;
    await tester.ensureVisible(destinationMenu);
    await tester.tap(destinationMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('route-comfort-summary')), findsNothing);
    expect(find.text('78/100'), findsNothing);
  });

  testWidgets('shows the complete comfort bar at the medium sheet size',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final model = MapScreenViewModel(store: _SettingsStore())
      ..destination = Place('Ziel', const LatLng(48.3, 11.7))
      ..route = MapRoute(
        CycleRoute(
          const [],
          4200,
          1200,
          comfort: const RouteComfort(
            index: 78,
            coverage: 82,
            sufficientCoverage: true,
            distribution: RouteComfortDistribution(
              black: 2,
              red: 7,
              yellow: 18,
              green: 68,
              unrated: 5,
            ),
          ),
        ),
        MapRouteState.SHOWN,
      );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => showRoutePlannerSheet(context, model: model),
              child: const Text('Öffnen'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();

    final draggable = tester.widget<DraggableScrollableSheet>(
      find.byType(DraggableScrollableSheet),
    );
    await tester.drag(find.text('Route'), const Offset(0, 250));
    await tester.pumpAndSettle();
    final viewport = tester.getRect(find.byType(SingleChildScrollView).first);
    final comfortBar = tester.getRect(
      find.byKey(const ValueKey('comfort-segment-green')),
    );

    expect(draggable.controller!.size, 0.7);
    expect(comfortBar.top, greaterThanOrEqualTo(viewport.top));
    expect(comfortBar.bottom, lessThanOrEqualTo(viewport.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reuses and overwrites the selected saved route name',
      (tester) async {
    final original = SavedRoute(
      name: 'Isarrunde',
      start: Place('Start', const LatLng(48.1, 11.5)),
      stops: [Place('Alter Stopp', const LatLng(48.2, 11.6))],
      destination: Place('Ziel', const LatLng(48.3, 11.7)),
      isFavorite: true,
      favoriteOrder: 2,
    );
    final model = MapScreenViewModel(store: _SettingsStore())
      ..routeStart = original.start
      ..waypoints.addAll(original.stops)
      ..destination = original.destination
      ..selectedSavedRoute = original;
    final routesStore = _RoutesStore();

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => showRoutePlannerSheet(
                context,
                model: model,
                routesStore: routesStore,
              ),
              child: const Text('Öffnen'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.save_outlined));
    await tester.pumpAndSettle();

    expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'Isarrunde');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(routesStore.saved?.name, 'Isarrunde');
    expect(routesStore.saved?.isFavorite, isTrue);
    expect(routesStore.saved?.favoriteOrder, 2);
  });

  testWidgets('uses compact menus and recalculates roles after reorder',
      (tester) async {
    final model = MapScreenViewModel(store: _SettingsStore())
      ..routeStart = Place('Anfang', const LatLng(48.1, 11.5))
      ..waypoints.add(Place('Stopp', const LatLng(48.2, 11.6)))
      ..destination = Place('Ende', const LatLng(48.3, 11.7));

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => showRoutePlannerSheet(context, model: model),
              child: const Text('Öffnen'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();

    final draggable = tester.widget<DraggableScrollableSheet>(
      find.byType(DraggableScrollableSheet),
    );
    expect(draggable.initialChildSize, 1);
    expect(draggable.minChildSize, 0.7);
    expect(draggable.maxChildSize, 1);
    expect(draggable.snapSizes, [0.7, 1]);
    expect(find.byType(BottomSheetDragHandle), findsOneWidget);

    expect(find.byIcon(Icons.info_outline), findsNothing);
    expect(find.byIcon(Icons.save_outlined), findsOneWidget);
    final saveButton = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.save_outlined),
    );
    expect(
      saveButton.style?.backgroundColor?.resolve({}),
      AppColors.secondaryButtonBackground,
    );
    expect(
      saveButton.style?.foregroundColor?.resolve({}),
      AppColors.uiPrimary,
    );
    expect(
      saveButton.style?.backgroundColor?.resolve({WidgetState.disabled}),
      AppColors.disabledBackground,
    );
    expect(
      saveButton.style?.foregroundColor?.resolve({WidgetState.disabled}),
      AppColors.disabledForeground,
    );
    expect(find.byTooltip('Schließen'), findsOneWidget);
    final title = tester.widget<Text>(find.text('Route'));
    expect(title.maxLines, 2);
    expect(title.overflow, isNull);
    final titleRight = tester.getTopRight(find.text('Route')).dx;
    final importLeft =
        tester.getTopLeft(find.byIcon(Icons.file_upload_outlined)).dx;
    final closeRect = tester.getRect(find.byTooltip('Schließen'));
    expect(importLeft - titleRight, lessThan(20));
    expect(closeRect.top,
        greaterThan(tester.getBottomLeft(find.text('Route')).dy));
    expect(closeRect.right,
        lessThan(tester.getTopLeft(find.text('Route berechnen')).dx));
    expect(
      tester
          .widget<CircleAvatar>(find.descendant(
              of: find.byType(RoutePointBadge).first,
              matching: find.byType(CircleAvatar)))
          .backgroundColor,
      AppColors.munichWaysOrange,
    );
    expect(
      tester
          .widget<CircleAvatar>(find.descendant(
              of: find.byType(RoutePointBadge).last,
              matching: find.byType(CircleAvatar)))
          .foregroundColor,
      AppColors.heroForeground,
    );
    expect(find.text('1'), findsOneWidget);
    final destinationRow = tester.widget<ListTile>(
      find.ancestor(of: find.text('Ende'), matching: find.byType(ListTile)),
    );
    expect(destinationRow.tileColor, AppColors.secondaryButtonBackground);
    expect(destinationRow.textColor, AppColors.uiPrimary);
    final calculateButton = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Route berechnen'),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      ),
    );
    expect(
      calculateButton.style?.backgroundColor?.resolve({}),
      AppColors.uiPrimary,
    );
    expect(calculateButton.style?.foregroundColor?.resolve({}), Colors.white);
    expect(
      tester.getSize(find.byTooltip('Route speichern')),
      const Size.square(48),
    );
    expect(
      tester.getSize(find.byTooltip('Schließen')),
      const Size.square(48),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    await tester.tap(find.byIcon(Icons.save_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Route speichern'), findsOneWidget);
    expect(find.text('Routenname'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Mehr Optionen').first);
    await tester.pumpAndSettle();
    expect(find.text('Ändern'), findsOneWidget);
    expect(find.text('Löschen'), findsOneWidget);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();

    final endPosition = tester.getCenter(find.text('Ende'));
    final startPosition = tester.getCenter(find.text('Anfang'));
    final gesture = await tester.startGesture(endPosition);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    final target = Offset(startPosition.dx, startPosition.dy - 32);
    for (var step = 1; step <= 8; step++) {
      await gesture.moveTo(
        Offset.lerp(endPosition, target, step / 8)!,
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    final newStartRow = find.ancestor(
      of: find.text('Ende'),
      matching: find.byType(ListTile),
    );
    expect(
      find.descendant(
        of: newStartRow,
        matching: find.byIcon(Icons.navigation),
      ),
      findsOneWidget,
    );
    final newDestinationRow = find.ancestor(
      of: find.text('Stopp'),
      matching: find.byType(ListTile),
    );
    expect(
      find.descendant(
        of: newDestinationRow,
        matching: find.byIcon(Icons.sports_score),
      ),
      findsOneWidget,
    );
  });

  testWidgets('highlights destination selection until a destination exists',
      (tester) async {
    final model = MapScreenViewModel(store: _SettingsStore());

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => showRoutePlannerSheet(context, model: model),
              child: const Text('Öffnen'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();

    final destinationRow = tester.widget<ListTile>(
      find.ancestor(
        of: find.text('Ziel auswählen'),
        matching: find.byType(ListTile),
      ),
    );
    expect(destinationRow.tileColor, AppColors.munichWaysOrange);
    expect(destinationRow.textColor, AppColors.heroForeground);

    final calculateButton = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Route berechnen'),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      ),
    );
    expect(calculateButton.onPressed, isNull);
    expect(
      calculateButton.style?.backgroundColor?.resolve({WidgetState.disabled}),
      AppColors.disabledBackground,
    );
    expect(
      calculateButton.style?.foregroundColor?.resolve({WidgetState.disabled}),
      AppColors.disabledForeground,
    );
  });

  testWidgets('uses dark surfaces for route planner states in dark mode',
      (tester) async {
    final model = MapScreenViewModel(store: _SettingsStore());

    await tester.pumpWidget(
      MaterialApp(
        theme: darkThemeData,
        darkTheme: darkThemeData,
        themeMode: ThemeMode.dark,
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => showRoutePlannerSheet(context, model: model),
              child: const Text('Öffnen'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();

    final startBackground = tester
        .widget<CircleAvatar>(
          find.ancestor(
            of: find.byIcon(Icons.navigation),
            matching: find.byType(CircleAvatar),
          ),
        )
        .backgroundColor;
    expect(
      startBackground,
      AppColors.munichWaysOrange,
    );
    final calculateButton = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Route berechnen'),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      ),
    );
    expect(
      calculateButton.style?.backgroundColor?.resolve({WidgetState.disabled}),
      darkThemeData.colorScheme.surfaceContainerHighest,
    );
    final disabledForeground =
        darkThemeData.colorScheme.onSurface.withValues(alpha: 0.38);
    expect(
      calculateButton.style?.foregroundColor?.resolve({WidgetState.disabled}),
      disabledForeground,
    );
    final saveButton = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.save_outlined),
    );
    expect(
      saveButton.style?.backgroundColor?.resolve({WidgetState.disabled}),
      darkThemeData.colorScheme.surfaceContainerHighest,
    );
    expect(
      saveButton.style?.foregroundColor?.resolve({WidgetState.disabled}),
      disabledForeground,
    );

    await tester.tap(find.byTooltip('Schließen'));
    await tester.pumpAndSettle();
    model.destination = Place('Zielort', const LatLng(48.3, 11.7));
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();

    final destinationRow = tester.widget<ListTile>(
      find.ancestor(of: find.text('Zielort'), matching: find.byType(ListTile)),
    );
    expect(
      destinationRow.tileColor,
      darkThemeData.colorScheme.secondaryContainer,
    );
    expect(
      destinationRow.textColor,
      darkThemeData.colorScheme.onSecondaryContainer,
    );
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  });

  testWidgets('opens large from the first intermediate stop', (tester) async {
    final model = MapScreenViewModel(store: _SettingsStore())
      ..routeStart = Place('Start', const LatLng(48.1, 11.5))
      ..waypoints.addAll([
        for (var index = 1; index <= 1; index++)
          Place('Zwischenziel $index', LatLng(48.1 + index / 100, 11.5)),
      ])
      ..destination = Place('Ziel', const LatLng(48.3, 11.7));

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => showRoutePlannerSheet(context, model: model),
              child: const Text('Öffnen'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();

    final draggable = tester.widget<DraggableScrollableSheet>(
      find.byType(DraggableScrollableSheet),
    );
    final handle = find.byType(BottomSheetDragHandle);
    expect(draggable.initialChildSize, 1);
    expect(tester.getTopLeft(handle).dy, lessThan(50));
    expect(find.text('Route berechnen'), findsOneWidget);
    expect(
      tester.getBottomRight(find.text('Route berechnen')).dy,
      lessThan(tester.view.physicalSize.height),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'many stops scroll down automatically while Calculate stays fixed',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final model = MapScreenViewModel(store: _SettingsStore())
      ..waypoints.addAll([
        for (var i = 0; i < 10; i++)
          Place('Stop $i', LatLng(48.1 + i / 100, 11.5))
      ])
      ..destination = Place('Ziel', const LatLng(48.3, 11.7));
    addTearDown(model.dispose);
    await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!),
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () =>
                        showRoutePlannerSheet(context, model: model),
                    child: const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final scroll = tester
        .widget<SingleChildScrollView>(find.byType(SingleChildScrollView).first)
        .controller!;
    expect(scroll.position.maxScrollExtent, greaterThan(0));
    expect(scroll.offset, closeTo(scroll.position.maxScrollExtent, 1));
    final calculate = find.text('Route berechnen');
    expect(calculate.hitTestable(), findsOneWidget);
    final bottom = tester.getBottomLeft(calculate).dy;
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(calculate.hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(calculate).dy, bottom);
    expect(find.text('Route').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('clears a custom start back to the current position',
      (tester) async {
    final model = MapScreenViewModel(store: _SettingsStore())
      ..routeStart = Place('Anfang', const LatLng(48.1, 11.5))
      ..destination = Place('Ziel', const LatLng(48.3, 11.7));

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => showRoutePlannerSheet(context, model: model),
              child: const Text('Öffnen'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();

    expect(find.text('Anfang'), findsOneWidget);
    expect(find.byTooltip('Aktuellen Standort verwenden'), findsOneWidget);
    await tester.tap(find.byTooltip('Aktuellen Standort verwenden'));
    await tester.pump();

    expect(find.text('Aktueller Standort'), findsOneWidget);
    expect(find.byTooltip('Aktuellen Standort verwenden'), findsNothing);
    final startBadge = tester.widget<CircleAvatar>(find.ancestor(
      of: find.byIcon(Icons.navigation),
      matching: find.byType(CircleAvatar),
    ));
    expect(startBadge.foregroundColor, AppColors.heroForeground);
    expect(
      tester
          .widget<CircleAvatar>(
            find.ancestor(
              of: find.byIcon(Icons.navigation),
              matching: find.byType(CircleAvatar),
            ),
          )
          .backgroundColor,
      AppColors.munichWaysOrange,
    );
  });

  testWidgets('header resizes route planner in both directions',
      (tester) async {
    final model = MapScreenViewModel(store: _SettingsStore())
      ..destination = Place('Ziel', const LatLng(48.3, 11.7));

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => showRoutePlannerSheet(context, model: model),
              child: const Text('Öffnen'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();

    final header = find.text('Route');
    final sheet = find.byType(DraggableScrollableSheet);
    final initialTop = tester.getTopLeft(sheet).dy;
    await tester.drag(header, const Offset(0, 250));
    await tester.pumpAndSettle();
    final middleTop = tester.getTopLeft(sheet).dy;
    expect(middleTop, greaterThan(initialTop + 100));

    await tester.drag(header, const Offset(0, -300));
    await tester.pumpAndSettle();
    final largeTop = tester.getTopLeft(sheet).dy;
    expect(largeTop, lessThan(middleTop - 100));

    await tester.drag(header, const Offset(0, 300));
    await tester.pumpAndSettle();
    final middleAgainTop = tester.getTopLeft(sheet).dy;
    expect(middleAgainTop, closeTo(middleTop, 2));

    await tester.drag(header, const Offset(0, 250));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
