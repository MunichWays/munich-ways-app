import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:munich_ways/common/logger_setup.dart';

class PoiGeoJsonRepository {
  PoiGeoJsonRepository({BaseCacheManager? cacheManager})
      : _cacheManager = cacheManager ?? _poiCacheManager;

  static const drinkingWaterUrl =
      'https://www.munichways.de/App/poi/drinking_water.geojson';
  static const publicToiletsUrl =
      'https://www.munichways.de/App/poi/public_toilets.geojson';
  static const bicycleRepairStationsUrl =
      'https://www.munichways.de/App/poi/bicycle_repair_stations.geojson';

  static final CacheManager _poiCacheManager = CacheManager(
    Config(
      'munichwaysPoiGeoJson',
      stalePeriod: const Duration(days: 7),
      maxNrOfCacheObjects: 12,
    ),
  );

  final BaseCacheManager _cacheManager;

  /// Emits cached POIs immediately, then a refreshed file when the weekly
  /// cache entry is stale. Download and parsing never participate in app start.
  Stream<Map<String, dynamic>> updates(String url, String description) async* {
    await for (final response in _cacheManager.getFileStream(
      url,
      withProgress: false,
    )) {
      if (response is! FileInfo) continue;
      final geoJson = await _read(response, description);
      if (geoJson != null) yield geoJson;
    }
  }

  /// Downloads fresh POIs for an explicit reload.
  ///
  /// The cached file is replaced only by a successful download. Offline or on
  /// a server error, the cached POIs are emitted instead, so a reload can never
  /// leave the next offline start without them.
  Stream<Map<String, dynamic>> reload(String url, String description) async* {
    FileInfo? downloaded;
    try {
      downloaded = await _cacheManager.downloadFile(url);
    } catch (error, stackTrace) {
      log.w(
        'Reloading $description POIs failed; keeping cached POIs',
        error: error,
        stackTrace: stackTrace,
      );
    }
    final geoJson =
        downloaded == null ? null : await _read(downloaded, description);
    if (geoJson != null) {
      yield geoJson;
    } else {
      yield* updates(url, description);
    }
  }

  Future<Map<String, dynamic>?> _read(
    FileInfo response,
    String description,
  ) async {
    try {
      final total = Stopwatch()..start();
      final contents = await response.file.readAsString();
      final readMilliseconds = total.elapsedMilliseconds;
      // These files are small, while returning their nested GeoJSON maps
      // from an isolate has intermittently stalled Android devices. Parsing
      // locally avoids the isolate result copy and keeps all three optional
      // POI streams independent from worker-isolate failures.
      final geoJson = parsePoiFeatureCollection(contents);
      total.stop();
      log.d(
        '$description POIs loaded: '
        '${(geoJson['features'] as List<dynamic>).length} features, '
        '${contents.length} chars in ${total.elapsedMilliseconds} ms '
        '(read $readMilliseconds ms)',
      );
      return geoJson;
    } catch (error, stackTrace) {
      // Keep listening: a stale malformed file may still be followed by a
      // valid network response. Optional POIs must never affect the map.
      log.w(
        'Loading $description POIs failed',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Stream<Map<String, dynamic>> drinkingWaterUpdates() =>
      updates(drinkingWaterUrl, 'drinking-water');

  Stream<Map<String, dynamic>> publicToiletsUpdates() =>
      updates(publicToiletsUrl, 'public-toilet');

  Stream<Map<String, dynamic>> bicycleRepairStationsUpdates() =>
      updates(bicycleRepairStationsUrl, 'bicycle-repair-station');
}

@visibleForTesting
Map<String, dynamic> parsePoiFeatureCollection(String contents) {
  final decoded = jsonDecode(contents);
  if (decoded is! Map<String, dynamic> ||
      decoded['type'] != 'FeatureCollection' ||
      decoded['features'] is! List) {
    throw const FormatException('Expected a GeoJSON FeatureCollection');
  }
  for (final feature in decoded['features'] as List<dynamic>) {
    if (feature is! Map<String, dynamic> ||
        feature['type'] != 'Feature' ||
        feature['geometry'] is! Map<String, dynamic>) {
      throw const FormatException('Invalid GeoJSON feature');
    }
  }
  return decoded;
}
