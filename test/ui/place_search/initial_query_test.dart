// An address opened from another app (#337) is searched without typing.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:munich_ways/api/geoapify_api.dart';
import 'package:munich_ways/api/munich_street_corrector.dart';
import 'package:munich_ways/api/nominatim_api.dart';
import 'package:munich_ways/api/place_search_query.dart';
import 'package:munich_ways/api/recent_searches_store.dart';
import 'package:munich_ways/api/saved_routes_store.dart';
import 'package:munich_ways/model/place.dart';
import 'package:munich_ways/model/saved_route.dart';
import 'package:munich_ways/ui/place_search/place_search_screen_model.dart';
import 'package:munich_ways/ui/place_search/place_search_sheet.dart';

class _Store extends RecentSearchesStore {
  List<Place> stored = [];
  @override
  Future<List<Place>> load() async => [];
  @override
  Future<void> store(List<Place> places) async => stored = List.of(places);
}

class _Routes extends SavedRoutesStore {
  @override
  Future<List<SavedRoute>> load() async => [];
}

class _Geoapify extends GeoapifyApi {
  _Geoapify(this.result) : super(apiKey: 'test');
  final Future<List<Place>> Function() result;
  @override
  Future<List<Place>> search(String query, {LatLng? searchCenter}) => result();
}

class _Nominatim extends NominatimApi {
  _Nominatim(this.offline);
  final bool offline;
  @override
  Future<List<Place>> search(String query, {LatLng? searchCenter}) async =>
      offline ? throw Exception('SocketException') : [];
  @override
  Future<List<Place>> resolveEntrances(
          List<Place> places, String query) async =>
      places;
}

Place _address(String street, String number, String postcode,
        {String name = '', String city = 'München'}) =>
    Place(
        [if (name.isNotEmpty) name, '$street $number', '$postcode $city']
            .join(', '),
        const LatLng(48.1, 11.5),
        searchAddress: {
          'road': street,
          'house_number': number,
          'postcode': postcode,
          'city': city,
        });

void main() {
  const query = 'Schulstr. 5, 80634 München, Deutschland';

  Future<({List<Object?> results, _Store recents})> open(
      WidgetTester tester, Future<List<Place>> Function() search,
      {bool offline = false}) async {
    final results = <Object?>[];
    final recents = _Store();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => results.add(await showPlaceSearchSheet(
              context,
              initialQuery: query,
              enableSpeechInput: false,
              createViewModel: () => PlaceSearchScreenViewModel(
                recentSearchesRepo: recents,
                favoritesRepo: _Store(),
                savedRoutesRepo: _Routes(),
                api: _Geoapify(search),
                fallbackApi: _Nominatim(offline),
                streetCorrector:
                    MunichStreetCorrector.fromStreetNames(const []),
              ),
            )),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return (results: results, recents: recents);
  }

  testWidgets('one match is taken over without a tap', (tester) async {
    final place = _address('Schulstraße', '5', '80634');
    final sheet = await open(tester, () async => [place]);
    await tester.pumpAndSettle();
    expect(sheet.results, [place]);
    expect(sheet.recents.stored, [place]);
  });

  testWidgets('the exact address wins over similar results', (tester) async {
    final place = _address('Schulstraße', '5', '80634');
    final sheet = await open(
        tester,
        () async => [
              _address('Schulstraße', '5', '85737', city: 'Ismaning'),
              _address('Schulstraße', '5', '80634', name: 'Bäckerei'),
              _address('Schulstraße', '51', '80634'),
              place,
            ]);
    await tester.pumpAndSettle();
    expect(sheet.results, [place]);
  });

  testWidgets('several candidates are offered', (tester) async {
    final other = _address('Schulstraße', '7', '80634');
    final sheet = await open(
        tester, () async => [_address('Schulstraße', '3', '80634'), other]);
    await tester.pumpAndSettle();
    expect(sheet.results, isEmpty);
    expect(find.text(query), findsOneWidget);
    await tester.tap(find.text(other.displayName!));
    await tester.pumpAndSettle();
    expect(sheet.results, [other]);
  });

  for (final offline in [true, false]) {
    testWidgets('hint and editable text without a result (offline: $offline)',
        (tester) async {
      final sheet = await open(
          tester, () async => offline ? throw Exception() : [],
          offline: offline);
      await tester.pumpAndSettle();
      expect(sheet.results, isEmpty);
      expect(
          find.textContaining(
              offline ? 'Adresssuche nicht erreichbar' : 'Keine Ergebnisse'),
          findsOneWidget);
      expect(find.textContaining('Exception'), findsNothing);
      expect(find.widgetWithText(TextField, query), findsOneWidget);
    });
  }

  testWidgets('a late result does not override edited text', (tester) async {
    final pending = Completer<List<Place>>();
    final sheet = await open(tester, () => pending.future);
    await tester.enterText(find.byType(TextField), 'S');
    pending.complete([_address('Schulstraße', '5', '80634')]);
    await tester.pumpAndSettle();
    expect(sheet.results, isEmpty);
    expect(find.byType(TextField), findsOneWidget);
  });

  test('recognizes a complete address', () {
    final address = _address('Schulstraße', '5', '80634');
    bool matches(String query, [Place? place]) => PlaceSearchQuery.isAddressOf(
        (place ?? address).displayName!,
        (place ?? address).searchAddress,
        query);
    expect(matches('Schulstraße 5, München'), isTrue);
    expect(matches('Schulstrasse 5 80634 München'), isTrue);
    expect(matches('Schulstr 5, 80634 München'), isTrue);
    expect(matches('Schulstraße 5'), isFalse);
    expect(matches('Schulstraße 51, 80634 München'), isFalse);
    expect(matches('Schulstraße 5, 85737 Ismaning'), isFalse);
    expect(matches('Schulstraße, München'), isFalse);
    expect(
        matches('Prinzregentenstr. 1, 81675 München',
            _address('Prinzregentenstraße', '1', '81675')),
        isTrue);
  });
}
