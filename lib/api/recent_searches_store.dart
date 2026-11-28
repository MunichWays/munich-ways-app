import 'dart:convert';
import 'dart:io';

import 'package:munich_ways/api/atomic_file.dart';
import 'package:munich_ways/api/initial_places_store.dart';
import 'package:munich_ways/model/example_places.dart';
import 'package:munich_ways/model/place.dart';

final initialPlacesStore = InitialPlacesStore(places: initialExamplePlaces());
var recentSearchesRepo = RecentSearchesStore();
var favoritePlacesRepo = RecentSearchesStore(fileName: "favoritePlaces.json");

class RecentSearchesStore {
  static const maxEntries = 25;
  RecentSearchesStore({
    String fileName = "recentSearches.json",
    InitialPlacesStore? initializer,
  })  : _fileName = fileName,
        _initializer = initializer ?? initialPlacesStore;

  final String _fileName;
  final InitialPlacesStore _initializer;

  Future<File> _getJsonFile() async {
    await _initializer.ensureInitialized();
    Directory directory = await _initializer.directoryProvider();
    return File("${directory.path}/$_fileName");
  }

  Future<List<Place>> load() async {
    final file = await _getJsonFile();
    if (!file.existsSync()) {
      // A queued store() may create the file first; never overwrite it.
      await _writes.run(() async {
        if (!file.existsSync()) await _write(file, const []);
      });
      return [];
    }
    return _read(file);
  }

  Future<List<Place>> _read(File file) async {
    final json = await file.readAsString();
    return RecentSearchesFile.fromJson(jsonDecode(json)).recentSearches;
  }

  /// Replaces the list. Writes are serialized with [add] and atomic, so a
  /// killed app or overlapping saves cannot leave a truncated file.
  Future<void> store(List<Place> places) {
    final snapshot = List<Place>.of(places);
    return _writes.run(() async => _write(await _getJsonFile(), snapshot));
  }

  Future<void> add(
    Place place, {
    int maxEntries = RecentSearchesStore.maxEntries,
  }) =>
      _writes.run(() async {
        // Read inside the queue: load() would wait for this very operation.
        final file = await _getJsonFile();
        final places = file.existsSync() ? await _read(file) : <Place>[];
        places.removeWhere(
          (entry) =>
              entry.displayName == place.displayName ||
              (entry.latLng.latitude == place.latLng.latitude &&
                  entry.latLng.longitude == place.latLng.longitude),
        );
        places.insert(0, place);
        await _write(file, places.take(maxEntries).toList());
      });

  final _writes = SerialFileWrites();

  Future<void> _write(File file, List<Place> places) =>
      writeFileAtomically(file, jsonEncode(RecentSearchesFile(places)));
}

class RecentSearchesFile {
  List<Place> recentSearches;

  RecentSearchesFile(this.recentSearches);

  Map<String, dynamic> toJson() => {'recentSearches': recentSearches};

  RecentSearchesFile.fromJson(Map<String, dynamic> json)
      : recentSearches = (json['recentSearches'] as List)
            .map((e) => Place.fromJson(e))
            .toList();
}
