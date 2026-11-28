import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:munich_ways/api/poi_geojson_repository.dart';

const _url = PoiGeoJsonRepository.drinkingWaterUrl;

String _collection(String id) => '''
  {"type": "FeatureCollection", "features": [{
    "type": "Feature",
    "geometry": {"type": "Point", "coordinates": [11.5, 48.1]},
    "properties": {"osm_id": "$id"}
  }]}''';

Future<FileInfo> _file(String name, String contents, FileSource source) async {
  final file = await MemoryCacheSystem().createFile(name);
  await file.writeAsString(contents);
  return FileInfo(
      file, source, DateTime.now().add(const Duration(days: 7)), _url);
}

/// Models the cache entry: only a successful download replaces it.
class _Cache implements BaseCacheManager {
  _Cache(this.cached);
  FileInfo? cached;
  FileInfo? download;

  @override
  Stream<FileResponse> getFileStream(String url,
      {String? key,
      Map<String, String>? headers,
      bool withProgress = false}) async* {
    final entry = cached;
    if (entry != null) yield entry;
  }

  @override
  Future<FileInfo> downloadFile(String url,
      {String? key,
      Map<String, String>? authHeaders,
      bool force = false}) async {
    final result = download;
    if (result == null) throw const HttpExceptionWithStatus(503, 'offline');
    cached = result;
    return result;
  }

  @override
  Future<void> removeFile(String key) async => cached = null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

void main() {
  test('keeps complete POI properties while validating GeoJSON', () {
    final result = parsePoiFeatureCollection('''
      {
        "type": "FeatureCollection",
        "properties": {"schemaVersion": 1},
        "features": [{
          "type": "Feature",
          "geometry": {"type": "Point", "coordinates": [11.5, 48.1]},
          "properties": {
            "amenity": "drinking_water",
            "osm_id": 123,
            "wheelchair": "yes"
          }
        }]
      }
    ''');

    expect(result['properties']['schemaVersion'], 1);
    final properties = result['features'][0]['properties'];
    expect(properties['osm_id'], 123);
    expect(properties['wheelchair'], 'yes');
  });

  test('rejects data that is not a GeoJSON FeatureCollection', () {
    expect(
      () => parsePoiFeatureCollection('{"type":"Feature","features":[]}'),
      throwsFormatException,
    );
  });

  test('an offline reload keeps and shows the cached POIs', () async {
    final cache =
        _Cache(await _file('cached', _collection('cached'), FileSource.Cache));
    final repository = PoiGeoJsonRepository(cacheManager: cache);

    final reloaded = await repository.reload(_url, 'drinking-water').toList();
    expect(reloaded.single['features'][0]['properties']['osm_id'], 'cached');
    // The next offline start still finds the POIs.
    final restarted = await repository.updates(_url, 'drinking-water').toList();
    expect(restarted.single['features'][0]['properties']['osm_id'], 'cached');
  });

  test('a successful reload replaces the cached POIs', () async {
    final cache =
        _Cache(await _file('cached', _collection('cached'), FileSource.Cache));
    cache.download =
        await _file('fresh', _collection('fresh'), FileSource.Online);
    final repository = PoiGeoJsonRepository(cacheManager: cache);

    final reloaded = await repository.reload(_url, 'drinking-water').toList();
    expect(reloaded.single['features'][0]['properties']['osm_id'], 'fresh');
    final restarted = await repository.updates(_url, 'drinking-water').toList();
    expect(restarted.single['features'][0]['properties']['osm_id'], 'fresh');
  });
}
