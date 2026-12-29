import 'package:munich_ways/model/route.dart';

/// Coarse Radl-Komfort for BRouter routes (#321): rates every section of the
/// route with the stage 1 rules of the Radkarte (cycling_rating_map_style.dart,
/// #315) on the OSM tags BRouter reports per section (`messages`, column
/// `WayTags`), and aggregates like the RadlNavi backend: scores black 0,
/// red 35, yellow 70, green 100, index from 70 % rated length.
///
/// The rules, as on the map:
/// - green: cycle paths, paths open to bicycles, tracks
/// - yellow: residential, minor and service streets
/// - red: primary, secondary and tertiary roads (also closed to bicycles:
///   nearly always with a cycle track beside)
/// - unpaved one level worse; motorways, trunks, ways closed to bicycles,
///   steps, driveways and parking aisles stay unrated
/// - crossings (footway/cycleway/path=crossing) yellow, as in the RadlNavi
///   Formel (which rates crossings of main roads red)
/// - one-way cycle paths are nearly always sidepaths: the map colours the
///   street beside them, a main road red. Riding them counts red as well.
RouteComfort? coarseRouteComfort(Object? messages) {
  if (messages is! List || messages.length < 2) return null;
  final header = messages.first;
  if (header is! List) return null;
  final distanceColumn = header.indexOf('Distance');
  final tagsColumn = header.indexOf('WayTags');
  if (distanceColumn < 0 || tagsColumn < 0) return null;

  final distances = <String, double>{
    'black': 0,
    'red': 0,
    'yellow': 0,
    'green': 0,
    'unrated': 0,
  };
  for (final row in messages.skip(1)) {
    if (row is! List ||
        row.length <= distanceColumn ||
        row.length <= tagsColumn) {
      return null;
    }
    final distance = double.tryParse(row[distanceColumn].toString());
    if (distance == null || distance < 0) return null;
    final rating = coarseWayRating(_tags(row[tagsColumn].toString()));
    distances[rating ?? 'unrated'] = distances[rating ?? 'unrated']! + distance;
  }

  final total = distances.values.fold(0.0, (sum, value) => sum + value);
  if (total <= 0) return null;
  final rated = total - distances['unrated']!;
  final coverage = rated / total;
  final sufficient = coverage >= 0.7;
  final score = _scores.entries
      .fold(0.0, (sum, entry) => sum + distances[entry.key]! * entry.value);
  final shares = _percentages(distances);
  return RouteComfort(
    index: sufficient ? (score / rated + 0.5).floor() : null,
    coverage: (coverage * 100 + 0.5).floor(),
    sufficientCoverage: sufficient,
    estimated: true,
    distribution: RouteComfortDistribution(
      black: shares['black']!,
      red: shares['red']!,
      yellow: shares['yellow']!,
      green: shares['green']!,
      unrated: shares['unrated']!,
    ),
  );
}

/// 'green', 'yellow', 'red' or null (unrated) for the OSM tags of one way.
String? coarseWayRating(Map<String, String> tags) {
  final highway = (tags['highway'] ?? '').replaceAll('_link', '');
  final bicycle = tags['bicycle'] ?? '';
  final bicycleAllowed = _bicycleAllowed.contains(bicycle);
  final kind = _kinds[highway];
  if (kind == null) return null;

  final mainRoad = kind == _Kind.main;
  if ((bicycle == 'no' || bicycle == 'dismount') &&
      !(mainRoad && bicycle == 'no')) {
    return null;
  }
  if (_noAccess.contains(tags['access']) && !bicycleAllowed) return null;
  if (kind == _Kind.service && _noRoute.contains(tags['service'] ?? '')) {
    return null;
  }
  if (kind == _Kind.path) {
    if (highway != 'cycleway' && (!bicycleAllowed || highway == 'steps')) {
      return null;
    }
    // A crossing crosses a street or railway (RadlNavi Formel version 4);
    // BRouter does not tell which, so not red for main roads here.
    if (_crossingKeys.any((key) => tags[key] == 'crossing')) {
      return _unpaved.contains(tags['surface']) ? 'red' : 'yellow';
    }
    if (_oneway.contains(tags['oneway'])) return 'red';
  }

  final unpaved = _unpaved.contains(tags['surface']);
  return switch (kind) {
    _Kind.path || _Kind.track => unpaved ? 'yellow' : 'green',
    _Kind.minor || _Kind.service => unpaved ? 'red' : 'yellow',
    _Kind.main => 'red',
  };
}

enum _Kind { path, track, minor, service, main }

/// OSM highway values in the OpenMapTiles classes the map rules use.
const _kinds = {
  'cycleway': _Kind.path,
  'path': _Kind.path,
  'footway': _Kind.path,
  'pedestrian': _Kind.path,
  'bridleway': _Kind.path,
  'steps': _Kind.path,
  'track': _Kind.track,
  'residential': _Kind.minor,
  'living_street': _Kind.minor,
  'unclassified': _Kind.minor,
  'road': _Kind.minor,
  'service': _Kind.service,
  'primary': _Kind.main,
  'secondary': _Kind.main,
  'tertiary': _Kind.main,
};

const _scores = {'black': 0, 'red': 35, 'yellow': 70, 'green': 100};
const _bicycleAllowed = {'yes', 'designated', 'permissive'};
const _noAccess = {'no', 'private'};
const _noRoute = {'driveway', 'parking_aisle'};
const _oneway = {'yes', '1', 'true', '-1'};
const _crossingKeys = ['footway', 'cycleway', 'path'];

/// OpenMapTiles' unpaved surfaces.
const _unpaved = {
  'unpaved',
  'compacted',
  'dirt',
  'earth',
  'fine_gravel',
  'grass',
  'grass_paver',
  'gravel',
  'gravel_turf',
  'ground',
  'ice',
  'mud',
  'pebblestone',
  'salt',
  'sand',
  'snow',
  'woodchips',
};

Map<String, String> _tags(String wayTags) => {
      for (final tag in wayTags.split(' '))
        if (tag.contains('='))
          tag.substring(0, tag.indexOf('=')):
              tag.substring(tag.indexOf('=') + 1),
    };

/// Whole percentages that add up to 100 (largest remainders, as the backend).
Map<String, int> _percentages(Map<String, double> distances) {
  final total = distances.values.fold(0.0, (sum, value) => sum + value);
  final exact = {
    for (final entry in distances.entries) entry.key: entry.value / total * 100,
  };
  final result = {
    for (final entry in exact.entries) entry.key: entry.value.floor(),
  };
  var remainder = 100 - result.values.fold(0, (sum, value) => sum + value);
  final byRemainder = exact.keys.toList()
    ..sort(
        (a, b) => (exact[b]! - result[b]!).compareTo(exact[a]! - result[a]!));
  for (final key in byRemainder) {
    if (remainder-- <= 0) break;
    result[key] = result[key]! + 1;
  }
  return result;
}
