import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/common/logger_setup.dart';
import 'package:munich_ways/routing/oberbayern_coverage.dart'
    show RoutingCoverage;
import 'package:path_provider/path_provider.dart';

/// Region RadlNavi routes in, published by the RadlNavi web frontend: Bavaria
/// since munichways-radlnavi #55. A changed region needs no app release. Test
/// builds may point to a test frontend with
/// `--dart-define=RADLNAVI_REGION_URL=…`.
const radlNaviRegionUrl = String.fromEnvironment(
  'RADLNAVI_REGION_URL',
  defaultValue: 'https://radlnavi.munichways.de/region.json',
);

/// The RadlNavi routing boundary.
///
/// Uses the last stored `region.json`, otherwise the bundled copy of it
/// ([bundledAssetPath], Bavaria as of 04.12.2026), so routing and the map never wait for the network and behave as
/// before when the file is unreachable. The first use loads the current file
/// once in the background; a valid newer boundary replaces the stored one and
/// is announced on [updates]. A file that is malformed or does not contain
/// Munich is ignored, so a broken publication cannot send every route to
/// BRouter.
class RadlNaviRegion implements RoutingCoverage {
  RadlNaviRegion({
    this.url = radlNaviRegionUrl,
    Future<Directory> Function()? directoryProvider,
    Future<String> Function()? loadBundled,
    Client? client,
    this.downloadTimeout = const Duration(seconds: 10),
  })  : _directoryProvider =
            directoryProvider ?? getApplicationSupportDirectory,
        _loadBundled =
            loadBundled ?? (() => rootBundle.loadString(bundledAssetPath)),
        _client = client;

  /// Shared by routing and the map, so the file is loaded once per start.
  static final RadlNaviRegion shared = RadlNaviRegion();

  static const fileName = 'radlnavi_region.json';

  /// The published `region.json` at the time of the release, for the first
  /// start without network. Refresh it when RadlNavi changes its region.
  static const bundledAssetPath = 'assets/routing/radlnavi_region.json';

  /// Every RadlNavi region contains Munich.
  static const LatLng _munich = LatLng(48.137154, 11.576124);

  final String url;
  final Duration downloadTimeout;
  final Future<Directory> Function() _directoryProvider;
  final Future<String> Function() _loadBundled;
  final Client? _client;
  final StreamController<Map<String, dynamic>> _updates =
      StreamController<Map<String, dynamic>>.broadcast();

  Future<_Region>? _region;
  Future<void>? _refresh;

  /// The current boundary as a GeoJSON FeatureCollection, for the map.
  Future<Map<String, dynamic>> get featureCollection async =>
      (await _current()).featureCollection;

  /// A newer boundary replaced the current one.
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  /// Completes when the background download has finished or failed.
  Future<void> get refreshed async {
    await _current();
    await _refresh;
  }

  @override
  Future<bool> contains(LatLng point) async =>
      (await _current()).contains(point);

  Future<_Region> _current() {
    final region = _region ??= _loadLocal();
    _refresh ??= region.then((_) => _download()).catchError((_) {});
    return region;
  }

  Future<_Region> _loadLocal() async {
    try {
      final file = await _file();
      if (await file.exists()) {
        final stored = _Region.parse(await file.readAsString());
        if (stored != null) return stored;
        log.w('Stored RadlNavi region is invalid; using the bundled one');
      }
    } catch (error, stackTrace) {
      log.w('Reading the stored RadlNavi region failed',
          error: error, stackTrace: stackTrace);
    }
    final bundled = _Region.parse(await _loadBundled());
    if (bundled == null) throw StateError('Bundled RadlNavi region invalid');
    return bundled;
  }

  Future<void> _download() async {
    final client = _client ?? Client();
    try {
      final response = await client.get(Uri.parse(url), headers: {
        'Accept': 'application/json',
        'User-Agent': 'com.munichways.app/flutter',
      }).timeout(downloadTimeout);
      if (response.statusCode != 200) {
        log.i('RadlNavi region: HTTP ${response.statusCode}');
        return;
      }
      final body = utf8.decode(response.bodyBytes);
      final downloaded = _Region.parse(body);
      if (downloaded == null) {
        log.w('RadlNavi region ignored: invalid or without Munich');
        return;
      }
      final current = await _region!;
      if (current.source == body) return;
      _region = Future.value(downloaded);
      log.i('RadlNavi region updated: '
          '${downloaded.pointCount} boundary points');
      _updates.add(downloaded.featureCollection);
      await _store(body);
    } catch (error) {
      log.i('RadlNavi region unavailable: ${error.runtimeType}');
    } finally {
      if (_client == null) client.close();
    }
  }

  Future<void> _store(String body) async {
    try {
      final file = await _file();
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(body, flush: true);
      await temp.rename(file.path);
    } catch (error, stackTrace) {
      log.w('Storing the RadlNavi region failed',
          error: error, stackTrace: stackTrace);
    }
  }

  Future<File> _file() async =>
      File('${(await _directoryProvider()).path}/$fileName');
}

/// Polygons with holes; a point counts when it lies in any polygon.
class _Region {
  _Region(this.source, this.featureCollection, this._polygons);

  final String source;
  final Map<String, dynamic> featureCollection;
  final List<List<List<LatLng>>> _polygons;

  int get pointCount => _polygons.fold(
      0,
      (sum, polygon) =>
          sum + polygon.fold(0, (count, ring) => count + ring.length));

  bool contains(LatLng point) => _polygons.any((rings) =>
      _inRing(point, rings.first) &&
      !rings.skip(1).any((hole) => _inRing(point, hole)));

  /// Null for anything but a FeatureCollection of (Multi)Polygons that
  /// contains Munich.
  static _Region? parse(String source) {
    try {
      final json = jsonDecode(source);
      if (json is! Map<String, dynamic> ||
          json['type'] != 'FeatureCollection' ||
          json['features'] is! List) {
        return null;
      }
      final polygons = <List<List<LatLng>>>[];
      for (final feature in json['features'] as List) {
        final geometry = feature is Map ? feature['geometry'] : null;
        if (geometry is! Map) continue;
        final coordinates = geometry['coordinates'];
        if (geometry['type'] == 'Polygon') {
          polygons.add(_polygon(coordinates));
        } else if (geometry['type'] == 'MultiPolygon') {
          for (final polygon in coordinates as List) {
            polygons.add(_polygon(polygon));
          }
        }
      }
      final region = _Region(source, json, polygons);
      if (polygons.isEmpty || !region.contains(RadlNaviRegion._munich)) {
        return null;
      }
      return region;
    } catch (_) {
      return null;
    }
  }

  static List<List<LatLng>> _polygon(Object? raw) {
    final rings = [
      for (final ring in raw as List)
        [
          for (final position in ring as List)
            LatLng(
              ((position as List)[1] as num).toDouble(),
              (position[0] as num).toDouble(),
            ),
        ],
    ];
    if (rings.isEmpty || rings.any((ring) => ring.length < 4)) {
      throw const FormatException('Invalid polygon');
    }
    return rings;
  }

  static bool _inRing(LatLng point, List<LatLng> ring) {
    var inside = false;
    for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      final current = ring[i];
      final previous = ring[j];
      final crossesLatitude = (current.latitude > point.latitude) !=
          (previous.latitude > point.latitude);
      if (!crossesLatitude) continue;
      final crossingLongitude = (previous.longitude - current.longitude) *
              (point.latitude - current.latitude) /
              (previous.latitude - current.latitude) +
          current.longitude;
      if (point.longitude < crossingLongitude) inside = !inside;
    }
    return inside;
  }
}
