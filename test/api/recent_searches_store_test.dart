import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/api/initial_places_store.dart';
import 'package:munich_ways/api/recent_searches_store.dart';
import 'package:munich_ways/model/example_places.dart';
import 'package:munich_ways/model/place.dart';

void main() {
  late Directory directory;
  late InitialPlacesStore initializer;
  late RecentSearchesStore recent;
  late RecentSearchesStore favorites;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('recent_searches_test_');
    initializer = InitialPlacesStore(
      places: initialExamplePlaces(),
      directoryProvider: () async => directory,
    );
    recent = RecentSearchesStore(initializer: initializer);
    favorites = RecentSearchesStore(
      fileName: 'favoritePlaces.json',
      initializer: initializer,
    );
  });
  tearDown(() async => directory.delete(recursive: true));

  test('home and search load the same examples without a startup call',
      () async {
    final lists = await Future.wait([recent.load(), favorites.load()]);
    expect(lists[0], initialExamplePlaces());
    expect(lists[1], initialExamplePlaces());
    expect(lists[1].map((place) => place.favoriteOrder), [0, 1]);
  });

  test('adding a destination keeps examples and deduplicates by coordinates',
      () async {
    final destination = Place('My destination', const LatLng(48.1, 11.5));
    await recent.add(destination);
    expect(await recent.load(), [destination, ...initialExamplePlaces()]);
    final renamed =
        Place('Renamed example', exampleDestinations.first.location);
    await recent.add(renamed);
    expect(await recent.load(),
        [renamed, destination, initialExamplePlaces().last]);
  });

  test('explicitly clearing before the first load stays empty', () async {
    await recent.store([]);
    expect(await recent.load(), isEmpty);
    expect(await favorites.load(), initialExamplePlaces());
  });

  test('an existing empty list prevents seeding the other list on update',
      () async {
    await File('${directory.path}/recentSearches.json')
        .writeAsString('{"recentSearches":[]}');
    expect(await recent.load(), isEmpty);
    expect(await favorites.load(), isEmpty);
  });

  test('overlapping additions keep every destination', () async {
    await recent.store([]);
    final first = Place('First', const LatLng(48.11, 11.51));
    final second = Place('Second', const LatLng(48.12, 11.52));
    final third = Place('Third', const LatLng(48.13, 11.53));
    await Future.wait(
        [recent.add(first), recent.add(second), recent.add(third)]);
    expect(await recent.load(), [third, second, first]);
  });

  test('an unawaited store is applied before a later addition', () async {
    final kept = Place('Kept', const LatLng(48.14, 11.54));
    final added = Place('Added', const LatLng(48.15, 11.55));
    unawaited(recent.store([kept]));
    await recent.add(added);
    expect(await recent.load(), [added, kept]);
  });

  test('adding after the list file disappeared neither hangs nor fails',
      () async {
    await recent.load();
    await File('${directory.path}/recentSearches.json').delete();
    final destination = Place('Fresh', const LatLng(48.16, 11.56));
    await recent.add(destination).timeout(const Duration(seconds: 5));
    expect(await recent.load(), [destination]);
  });

  test('an unfinished temporary write keeps the previous list', () async {
    final kept = Place('Kept', const LatLng(48.17, 11.57));
    await recent.store([kept]);
    await File('${directory.path}/recentSearches.json.tmp')
        .writeAsString('{"recentSearches": [{"na');
    expect(await recent.load(), [kept]);
  });

  test('completed store is immediately readable by a new reader', () async {
    final destination = Place('Saved destination', const LatLng(48.3, 11.7));
    await recent.store([destination]);
    expect(
      await RecentSearchesStore(initializer: initializer).load(),
      [destination],
    );
  });
}
