import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:munich_ways/api/geoapify_api.dart';
import 'package:munich_ways/api/munich_street_corrector.dart';
import 'package:munich_ways/api/nominatim_api.dart';
import 'package:munich_ways/api/recent_searches_store.dart';
import 'package:munich_ways/api/saved_routes_store.dart';
import 'package:munich_ways/model/place.dart';
import 'package:munich_ways/model/saved_route.dart';
import 'package:munich_ways/ui/place_search/saved_search.dart';
import 'package:munich_ways/ui/place_search/place_search_body.dart';
import 'package:munich_ways/ui/place_search/place_search_screen_model.dart';

const _home = LatLng(48.1, 11.5);

Place _favorite(String name, [LatLng position = _home]) =>
    Place('Schulstraße 5, 80634 München', position).renamed(name);

class _Store extends RecentSearchesStore {
  _Store(this.places);
  List<Place> places;
  @override
  Future<List<Place>> load() async => List.of(places);
  @override
  Future<void> store(List<Place> places) async => this.places = List.of(places);
}

class _Routes extends SavedRoutesStore {
  _Routes(this.routes);
  final List<SavedRoute> routes;
  @override
  Future<List<SavedRoute>> load() async => List.of(routes);
}

SavedRoute _route(String name, {bool isFavorite = false}) => SavedRoute(
    name: name,
    start: null,
    stops: const [],
    destination: Place('Tierpark, 81543 München', _home),
    isFavorite: isFavorite);

class _Geoapify extends GeoapifyApi {
  _Geoapify(this.result) : super(apiKey: 'test');
  final Future<List<Place>> Function() result;
  final queries = <String>[];
  @override
  Future<List<Place>> search(String query, {LatLng? searchCenter}) {
    queries.add(query);
    return result();
  }
}

class _Nominatim extends NominatimApi {
  _Nominatim({this.offline = false});
  final bool offline;
  @override
  Future<List<Place>> search(String query, {LatLng? searchCenter}) async =>
      offline ? throw Exception('offline') : [];
  @override
  Future<List<Place>> resolveEntrances(
          List<Place> places, String query) async =>
      places;
}

void main() {
  List<String?> found(List<String> names, String query) =>
      searchSaved([for (final name in names) _favorite(name)], query)
          .map((place) => (place as Place).displayName)
          .toList();

  test('ignores case, accents and umlauts and accepts parts of a name', () {
    expect(found(['Marina'], 'marina'), ['Marina']);
    expect(found(['Marina'], ' MARI '), ['Marina']);
    expect(found(['Marina'], 'Marina.'), ['Marina']);
    expect(found(['Marina Huber'], 'Huber'), ['Marina Huber']);
    expect(found(['Marina Huber'], 'huber marina'), ['Marina Huber']);
    for (final query in ['Müller', 'Mueller', 'Muller', 'mull', 'Mu\u0308l']) {
      expect(found(['Familie Müller'], query), ['Familie Müller'],
          reason: query);
    }
    expect(found(['René'], 'Rene'), ['René']);
    expect(found(['Rene'], 'René'), ['Rene']);
    expect(found(['Иван'], 'иван'), ['Иван']);
    expect(found(['Bo'], 'Bo'), ['Bo']);
  });

  test('finds spelling variants of speech recognition', () {
    for (final (name, query) in [
      ('Marina', 'Marena'),
      ('Yann', 'Jan'),
      ('Jan', 'Yann'),
      ('Philipp', 'Filip'),
      ('Katharina', 'Catarina'),
      ('Christoph', 'Kristof'),
      ('Meier', 'Mayer'),
      ('Marina Huber', 'Marena Huber'),
    ]) {
      expect(found([name], query), [name], reason: query);
    }
    // A similar name must not appear beside the one that was meant.
    expect(found(['Marina', 'Martina'], 'Marina'), ['Marina']);
  });

  test('does not offer unrelated favorites', () {
    for (final query in [
      '',
      ' . ',
      'Marienplatz',
      'Anna',
      'München',
      'Schulstraße 12',
      'Max',
    ]) {
      expect(found(['Marina', 'Jan', 'Büro'], query), isEmpty, reason: query);
    }
  });

  test('matches an address favorite only by street and exact spelling', () {
    final address = [Place('Bergstraße 5, 81539 München', _home)];
    expect(searchSaved(address, 'Bergstr'), address);
    expect(searchSaved(address, 'München'), isEmpty);
    expect(searchSaved(address, 'Burgstraße'), isEmpty);
    expect(searchSaved(address, 'Bergstraße 6'), isEmpty);
  });

  test('renaming keeps the address, also after a restart', () {
    var place = Place('Schulstraße 5, 80634 München', _home, favoriteOrder: 1)
        .renamed('Marina');
    place = Place.fromJson(jsonDecode(jsonEncode(place)));
    place = place.withFavoriteOrder(2).renamed('Marina privat');
    expect(place.displayName, 'Marina privat');
    expect(place.address, 'Schulstraße 5, 80634 München');
    expect(place.favoriteOrder, 2);
    expect(place.renamed('Schulstraße 5, 80634 München').address, isNull);
    // Renamed with an older app version: the address is unknown.
    expect(Place('Marina', _home).renamed('Marina privat').address, isNull);
    expect(Place(null, _home).renamed('Marina').address, isNull);
  });

  PlaceSearchScreenViewModel modelWith(_Geoapify api,
      {bool offline = false,
      List<Place> recents = const [],
      List<SavedRoute> routes = const []}) {
    final model = PlaceSearchScreenViewModel(
      recentSearchesRepo: _Store(recents),
      favoritesRepo: _Store([_favorite('Marina')]),
      savedRoutesRepo: _Routes(routes),
      api: api,
      fallbackApi: _Nominatim(offline: offline),
      streetCorrector: MunichStreetCorrector.fromStreetNames(const []),
    );
    addTearDown(model.dispose);
    return model;
  }

  Future<List<Object>> pump(
      WidgetTester tester, PlaceSearchScreenViewModel model,
      {bool showSavedRoutes = true}) async {
    final selected = <Object>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListenableBuilder(
          listenable: model,
          builder: (_, __) => PlaceSearchBody(
              model: model,
              showSavedRoutes: showSavedRoutes,
              onSelected: selected.add),
        ),
      ),
    ));
    await tester.pump();
    return selected;
  }

  testWidgets('shows the favorite at once and adds the addresses below',
      (tester) async {
    final pending = Completer<List<Place>>();
    final api = _Geoapify(() => pending.future);
    final model = modelWith(api);
    final selected = await pump(tester, model);

    final search = model.startSearch('Mari');
    await tester.pump();
    expect(find.text('Marina'), findsOneWidget);
    expect(find.text('Schulstraße 5, 80634 München'), findsOneWidget);
    expect(find.byIcon(Icons.star), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    pending.complete([
      Place('Marienplatz, 80331 München', const LatLng(48.137, 11.576)),
      Place('Schulstraße 5, 80634 München', _home),
    ]);
    await search;
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.getTopLeft(find.text('Marina')).dy,
        lessThan(tester.getTopLeft(find.textContaining('Marienplatz')).dy));
    // The favorite's own address is not listed a second time.
    expect(find.text('Schulstraße 5, 80634 München'), findsOneWidget);
    // Only the entered text reaches the address search.
    expect(api.queries, ['Mari']);

    await tester.tap(find.text('Marina'));
    expect((selected.single as Place).latLng, _home);
    expect(model.recentSearches.single.displayName, 'Marina');

    model.resetSearch();
    expect(model.savedMatches(includeRoutes: true), isEmpty);
  });

  testWidgets('also finds recent destinations and routes', (tester) async {
    final recent = _favorite('Marinas Büro', const LatLng(48.2, 11.6));
    final route = _route('Mit Marina zum Tierpark');
    final model = modelWith(_Geoapify(() async => []), recents: [
      recent,
      // The favorite itself is usually among the recent destinations too.
      _favorite('Marina'),
      Place('Sendlinger Tor, 80336 München', const LatLng(48.13, 11.56)),
    ], routes: [
      route,
      _route('Isarrunde'),
      _route('Marina Lieblingsroute', isFavorite: true),
    ]);
    final selected = await pump(tester, model);
    await model.startSearch('Marina');
    await tester.pump();

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Marina'), lessThan(top('Marinas Büro')));
    expect(top('Marina Lieblingsroute'), lessThan(top('Marinas Büro')));
    expect(top('Marinas Büro'), lessThan(top('Mit Marina zum Tierpark')));
    expect(find.byIcon(Icons.star), findsNWidgets(2));
    expect(find.byIcon(Icons.history), findsOneWidget);
    expect(find.byIcon(Icons.route), findsOneWidget);
    expect(find.text('Route nach Tierpark, 81543 München'), findsNWidgets(2));
    expect(find.text('Isarrunde'), findsNothing);
    expect(find.textContaining('Sendlinger Tor'), findsNothing);

    await tester.tap(find.text('Mit Marina zum Tierpark'));
    await tester.tap(find.text('Marinas Büro'));
    expect(selected, [route, recent]);

    await model.startSearch('Isarunde');
    expect(model.savedMatches(includeRoutes: true), hasLength(1));
  });

  testWidgets('a route planner stop offers no routes', (tester) async {
    final model = modelWith(_Geoapify(() async => []),
        routes: [_route('Marina zum Tierpark')]);
    await pump(tester, model, showSavedRoutes: false);
    await model.startSearch('Marina');
    await tester.pump();
    expect(find.text('Marina'), findsOneWidget);
    expect(find.text('Marina zum Tierpark'), findsNothing);
  });

  testWidgets('a short part of a name does not bury the address results',
      (tester) async {
    final model = modelWith(_Geoapify(() async => []), recents: [
      for (var i = 0; i < 20; i++)
        Place('Bergstraße $i, 81539 München', LatLng(48.0 + i / 100, 11.6)),
    ]);
    await pump(tester, model);
    await model.startSearch('str');
    final matches = model.savedMatches(includeRoutes: true).cast<Place>();
    expect(matches, hasLength(maxSavedMatchesPerKind));
    expect(matches.first.displayName, startsWith('Bergstraße 0'));
    await model.startSearch('Bergstraße 17');
    expect(model.savedMatches(includeRoutes: true), hasLength(1));
  });

  testWidgets('finds the favorite offline', (tester) async {
    final model =
        modelWith(_Geoapify(() async => throw Exception('')), offline: true);
    final selected = await pump(tester, model);
    await model.startSearch('Marena');
    await tester.pump();
    expect(model.loading, isFalse);
    expect(find.textContaining('Adresssuche nicht erreichbar'), findsOneWidget);
    await tester.tap(find.text('Marina'));
    expect(selected, hasLength(1));
  });

  testWidgets('no address result: only the favorite, no failure message',
      (tester) async {
    final model = modelWith(_Geoapify(() async => []));
    await pump(tester, model);
    await model.startSearch('Marina');
    await tester.pump();
    expect(find.text('Marina'), findsOneWidget);
    expect(find.textContaining('Keine Ergebnisse'), findsNothing);
    await model.startSearch('xyz');
    await tester.pump();
    expect(find.textContaining('Keine Ergebnisse'), findsOneWidget);
  });
}
