import 'dart:math' as math;

/// Where the colour of a way on the Radkarte comes from.
enum RatedWaySource {
  /// `class:bicycle`, the OSM rating level mapped by the OSM community.
  osmRatingLevel,

  /// The MunichWays formula (RadlNavi rating tiles, Bavaria).
  formula,

  /// The worldwide rating by type of way and surface, where neither of the
  /// above exists, i.e. outside Bavaria (#315).
  coarse,
}

/// A way of the Radkarte under a long press, with what explains its colour.
///
/// In Bavaria it comes from the RadlNavi rating tiles (#320): `rating`,
/// `source` and `reason` per way, the OSM way id as feature id. Outside it
/// comes from the OpenMapTiles street data the stage-1 layers colour.
class RatedWay {
  const RatedWay({
    required this.rating,
    required this.source,
    this.reason,
    this.osmId,
    this.streetClass,
    this.subclass,
    this.unpaved = false,
  });

  /// 2 green, 1 yellow, -1 red, -2 black (a gap in the network).
  final int rating;
  final RatedWaySource source;

  /// Base and steps of a tile rating, see [explainRatedWay].
  final String? reason;

  /// Only in Bavaria: the OpenMapTiles data carry no way ids.
  final int? osmId;

  /// OpenMapTiles `class`, `subclass` and `surface` of a coarse rating.
  final String? streetClass;
  final String? subclass;
  final bool unpaved;

  static const _ratings = {2, 1, -1, -2};

  /// A feature of the RadlNavi tiles or of the stage-1 layers, or null.
  static RatedWay? fromFeature(Map<dynamic, dynamic> feature) {
    final properties = feature['properties'];
    if (properties is! Map) return null;
    final tileRating = _asInt(properties['rating']);
    if (tileRating != null) {
      if (!_ratings.contains(tileRating)) return null;
      final reason = properties['reason'];
      return RatedWay(
        rating: tileRating,
        source: properties['source'] == 'munichways'
            ? RatedWaySource.osmRatingLevel
            : RatedWaySource.formula,
        reason: reason is String && reason.isNotEmpty ? reason : null,
        osmId: _asInt(feature['id']),
      );
    }
    final streetClass = properties['class']?.toString();
    final base = coarseBaseRating(streetClass);
    if (base == null) return null;
    // As the stage-1 style: unpaved one level worse, main roads stay red.
    final unpaved = properties['surface'] == 'unpaved' && base > -1;
    return RatedWay(
      rating: unpaved ? (base == 2 ? 1 : -1) : base,
      source: RatedWaySource.coarse,
      streetClass: streetClass,
      subclass: properties['subclass']?.toString(),
      unpaved: unpaved,
    );
  }

  /// Stage-1 rating of an OpenMapTiles street class before the surface.
  static int? coarseBaseRating(String? streetClass) => switch (streetClass) {
        'path' || 'track' => 2,
        'minor' || 'service' => 1,
        'primary' || 'secondary' || 'tertiary' => -1,
        _ => null,
      };

  static int? _asInt(Object? value) => switch (value) {
        int() => value,
        double() when value == value.roundToDouble() => value.toInt(),
        String() => int.tryParse(value),
        _ => null,
      };
}

/// The line feature nearest to [latitude]/[longitude] among [features] from
/// a rendered-features query around a long press; null without any line.
Map<dynamic, dynamic>? nearestLineFeature(
  List<dynamic> features,
  double latitude,
  double longitude,
) {
  // Local metres east/north of the press; exact enough within a few metres.
  final metresPerDegreeLat = 111320.0;
  final metresPerDegreeLng =
      metresPerDegreeLat * math.cos(latitude * math.pi / 180);
  (double, double) local(List<dynamic> coordinate) => (
        ((coordinate[0] as num).toDouble() - longitude) * metresPerDegreeLng,
        ((coordinate[1] as num).toDouble() - latitude) * metresPerDegreeLat,
      );
  double segmentDistance((double, double) a, (double, double) b) {
    final dx = b.$1 - a.$1, dy = b.$2 - a.$2;
    final length2 = dx * dx + dy * dy;
    final t = length2 == 0
        ? 0.0
        : (-(a.$1 * dx + a.$2 * dy) / length2).clamp(0.0, 1.0);
    final x = a.$1 + t * dx, y = a.$2 + t * dy;
    return math.sqrt(x * x + y * y);
  }

  Map<dynamic, dynamic>? best;
  var bestDistance = double.infinity;
  for (final feature in features) {
    if (feature is! Map) continue;
    final geometry = feature['geometry'];
    if (geometry is! Map) continue;
    final coordinates = geometry['coordinates'];
    final lines = switch (geometry['type']) {
      'LineString' => [coordinates],
      'MultiLineString' => coordinates,
      _ => null,
    };
    if (lines is! List) continue;
    try {
      for (final line in lines) {
        if (line is! List || line.isEmpty) continue;
        final points = [for (final c in line) local(c as List<dynamic>)];
        if (points.length == 1) points.add(points.first);
        for (var i = 1; i < points.length; i++) {
          final distance = segmentDistance(points[i - 1], points[i]);
          if (distance < bestDistance) {
            bestDistance = distance;
            best = feature;
          }
        }
      }
    } on Object {
      // Malformed geometry: the feature cannot be the nearest.
      continue;
    }
  }
  return best;
}

/// One line of "Warum diese Farbe?": a starting point, or a step up or down
/// the scale green, yellow, red, black.
class RatingReasonLine {
  const RatingReasonLine(this.text, [this.steps]);

  final String text;

  /// Null for the starting point and notes.
  final int? steps;
}

String ratingColourLabel(int rating, {required bool english}) =>
    switch (rating) {
      2 => english ? 'Green' : 'Grün',
      1 => english ? 'Yellow' : 'Gelb',
      -1 => english ? 'Red' : 'Rot',
      _ => english ? 'Black' : 'Schwarz',
    };

String ratingSourceLabel(RatedWaySource source, {required bool english}) =>
    switch (source) {
      RatedWaySource.osmRatingLevel =>
        english ? 'OSM rating level' : 'OSM-Bewertungs-Level',
      RatedWaySource.formula =>
        english ? 'MunichWays formula' : 'MunichWays Formel',
      RatedWaySource.coarse => english ? 'by type of way' : 'nach Art des Wegs',
    };

String ratingStepLabel(int steps, {required bool english}) {
  final n = steps.abs();
  if (steps == 0) return english ? 'no change' : 'keine Änderung';
  if (steps > 0) {
    if (n == 1) return english ? 'one step better' : 'eine Stufe besser';
    return english ? '$n steps better' : '$n Stufen besser';
  }
  if (n == 1) return english ? 'one step worse' : 'eine Stufe schlechter';
  return english ? '$n steps worse' : '$n Stufen schlechter';
}

/// Explains the colour of [way], as RadlNavi does
/// (frontend/src/ratingReason.ts; keep both in step). A tile reason reads
///   formula:       'path 2 | surface=gravel -1 | width=1.5 -1'
///   class:bicycle: 'class:bicycle=-1'
/// Null when the tiles carry no (readable) reason.
List<RatingReasonLine>? explainRatedWay(RatedWay way, {required bool english}) {
  final t = _ReasonTexts(english);
  switch (way.source) {
    case RatedWaySource.coarse:
      return [
        RatingReasonLine(t.start(
            t.coarseBase(way),
            ratingColourLabel(
                RatedWay.coarseBaseRating(way.streetClass) ?? way.rating,
                english: english))),
        if (way.unpaved)
          RatingReasonLine(
              english ? 'Surface: unpaved' : 'Oberfläche: unbefestigt', -1),
      ];
    case RatedWaySource.osmRatingLevel:
      final value =
          RegExp(r'^class:bicycle=(.+)$').firstMatch(way.reason ?? '')?[1];
      if (value == null) return null;
      return [
        RatingReasonLine(english
            ? 'The OSM community rated this way: class:bicycle = $value. '
                'It comes before the formula.'
            : 'Die OSM-Gemeinschaft hat diesen Weg bewertet: '
                'class:bicycle = $value. Das hat Vorrang vor der Formel.'),
      ];
    case RatedWaySource.formula:
      final reason = way.reason;
      if (reason == null) return null;
      final parts = reason.split(' | ');
      final base = RegExp(r'^(.*) (-?\d+)$').firstMatch(parts.first);
      if (base == null) return null;
      final rating = int.parse(base[2]!);
      final lines = [
        RatingReasonLine(t.start(t.base(base[1]!, rating),
            ratingColourLabel(rating, english: english))),
      ];
      for (final part in parts.skip(1)) {
        final step = RegExp(r'^(.*) ([+-]\d+)$').firstMatch(part);
        if (step != null) {
          lines.add(RatingReasonLine(t.step(step[1]!), int.parse(step[2]!)));
        } else if (part == 'sidepath at least red') {
          lines.add(RatingReasonLine(english
              ? 'Cycle paths beside roads are downgraded no further than red'
              : 'Radwege neben Straßen werden höchstens bis Rot abgewertet'));
        } else {
          lines.add(RatingReasonLine(part));
        }
      }
      return lines;
  }
}

class _ReasonTexts {
  const _ReasonTexts(this.english);

  final bool english;

  String start(String what, String colour) => english
      ? 'Starting point: $what – $colour'
      : 'Ausgangswert: $what – $colour';

  String base(String what, int rating) {
    switch (what) {
      case 'path':
        return english ? 'Path without motor traffic' : 'Weg ohne Autoverkehr';
      case 'sidepath of main road':
        return english
            ? 'Cycle path beside a main road'
            : 'Radweg neben einer Hauptstraße';
      case 'sidepath of minor street':
        return english
            ? 'Cycle path beside a minor street'
            : 'Radweg neben einer Nebenstraße';
      case 'crossing':
        return english
            ? 'Crossing of a street or railway'
            : 'Querung einer Straße oder Bahnlinie';
      case 'crossing of main road':
        return english
            ? 'Crossing of a main road'
            : 'Querung einer Hauptstraße';
      case 'oneway main road':
      case 'main road, worse side':
        final text = rating <= -2
            ? (english
                ? 'Main road without a cycle lane or cycle track (an advisory '
                    'lane is not enough: a gap in the network)'
                : 'Hauptstraße ohne Radfahrstreifen oder Radweg (ein '
                    'Schutzstreifen reicht nicht: Lücke im Radnetz)')
            : (english
                ? 'Main road with a cycle lane or cycle track'
                : 'Hauptstraße mit Radfahrstreifen oder Radweg');
        if (what == 'oneway main road') return text;
        return english
            ? '$text; the worse side counts'
            : '$text; maßgeblich ist die schlechtere Straßenseite';
    }
    final noMotor = RegExp(r'^(\S+) without motor vehicles$').firstMatch(what);
    if (noMotor != null) {
      final type = _label(_highway, noMotor[1]!);
      return english ? '$type without motor traffic' : '$type ohne Kfz-Verkehr';
    }
    return _label(_highway, what);
  }

  String coarseBase(RatedWay way) => switch (way.streetClass) {
        'path' when way.subclass == 'cycleway' =>
          english ? 'Cycle path' : 'Radweg',
        'path' =>
          english ? 'Path without motor traffic' : 'Weg ohne Autoverkehr',
        'track' => english ? 'Farm or forest track' : 'Feld- oder Waldweg',
        'minor' =>
          english ? 'Residential or minor street' : 'Wohn- oder Nebenstraße',
        'service' => _label(_highway, 'service'),
        _ => english ? 'Main or through road' : 'Haupt- oder Durchgangsstraße',
      };

  String step(String label) {
    final separator = label.indexOf('=');
    if (separator > 0) {
      final key = label.substring(0, separator);
      final value = label.substring(separator + 1);
      switch (key) {
        case 'smoothness':
        case 'cycleway:smoothness':
          return '${english ? 'Smoothness' : 'Ebenheit'}: '
              '${_label(_smoothness, value)}';
        case 'surface':
        case 'cycleway:surface':
          return '${english ? 'Surface' : 'Oberfläche'}: '
              '${_label(_surface, value)}';
        case 'tracktype':
          final grade = _label(_tracktype, value, fallback: '');
          final condition = english ? 'Track condition' : 'Wegzustand';
          return grade.isEmpty
              ? '$condition: $value'
              : '$condition: $value, $grade';
        case 'width':
          return '${english ? 'Width' : 'Breite'}: ${_width(value)}';
        case 'cycleway:width':
          return '${english ? 'Width of the cycle path' : 'Breite des Radwegs'}'
              ': ${_width(value)}';
      }
    }
    if (label == 'tram rails') {
      return english
          ? 'Tram rails on the carriageway'
          : 'Straßenbahngleise auf der Fahrbahn';
    }
    if (label == 'track without surface details') {
      return english
          ? 'No smoothness, track condition or surface mapped'
          : 'Keine Angaben zu Ebenheit, Wegzustand oder Oberfläche';
    }
    final bus = RegExp(r'^maxspeed (\d+) \+ bus route$').firstMatch(label);
    if (bus != null) {
      return english
          ? 'Speed limit ${bus[1]} and bus route'
          : 'Tempo ${bus[1]} und Buslinie';
    }
    return label;
  }

  String _width(String value) {
    final metres =
        RegExp(r'^(\d+(?:[.,]\d+)?)(?:\s*m)?$').firstMatch(value.trim())?[1];
    if (metres == null) return value;
    return english
        ? '${metres.replaceAll(',', '.')} m'
        : '${metres.replaceAll('.', ',')} Meter';
  }

  String _label(Map<String, (String, String)> labels, String value,
      {String? fallback}) {
    final label = labels[value];
    if (label == null) return fallback ?? value;
    return english ? label.$2 : label.$1;
  }

  // From RadlNavi frontend/src/streetDetails.ts: (German, English).
  static const _highway = {
    'residential': ('Wohnstraße', 'Residential street'),
    'path': ('Weg', 'Path'),
    'footway': ('Fußweg', 'Footpath'),
    'cycleway': ('Radweg', 'Cycle path'),
    'primary': ('Hauptverkehrsstraße', 'Main road'),
    'secondary': ('Übergeordnete Straße', 'Secondary road'),
    'tertiary': ('Verbindungsstraße', 'Connecting road'),
    'unclassified': ('Nebenstraße', 'Minor road'),
    'track': ('Wirtschaftsweg', 'Farm or forest track'),
    'service': ('Zufahrts- oder Erschließungsweg', 'Service road'),
    'living_street': ('Verkehrsberuhigter Bereich', 'Living street'),
    'pedestrian': ('Fußgängerzone', 'Pedestrian zone'),
    'road': ('Straße ohne nähere Einordnung', 'Road (not classified)'),
  };

  // Meanings follow https://wiki.openstreetmap.org/wiki/DE:Key:surface.
  static const _surface = {
    'asphalt': ('Asphalt', 'Asphalt'),
    'paving_stones': ('Pflastersteine', 'Paving stones'),
    'compacted': ('Verdichteter Belag', 'Compacted'),
    'sett': ('Natursteinpflaster', 'Sett'),
    'fine_gravel': ('Feiner Schotter', 'Fine gravel'),
    'gravel': ('Schotter', 'Gravel'),
    'pebblestone': ('Kieselsteine', 'Pebbles'),
    'concrete': ('Beton', 'Concrete'),
    'dirt': ('Erde', 'Dirt'),
    'paved': ('Befestigt', 'Paved'),
    'ground': ('Naturboden', 'Ground'),
    'wood': ('Holz', 'Wood'),
    'grass': ('Gras', 'Grass'),
    'unpaved': ('Unbefestigt', 'Unpaved'),
    'chipseal': ('Bitumen mit eingestreutem Splitt', 'Chip seal'),
    'grass_paver': ('Rasengittersteine', 'Grass pavers'),
    'concrete:plates': ('Betonplatten', 'Concrete plates'),
    'metal': ('Metall', 'Metal'),
    'sand': ('Sand', 'Sand'),
    'cobblestone': ('Kopfsteinpflaster', 'Cobblestones'),
    'unhewn_cobblestone': (
      'Unbehauenes Kopfsteinpflaster',
      'Unhewn cobblestones'
    ),
    'metal_grid': ('Metallgitter', 'Metal grid'),
    'earth': ('Erde', 'Earth'),
    'concrete:lanes': ('Betonspurbahnen', 'Concrete lanes'),
    'rock': ('Fels', 'Rock'),
    'cobblestone:flattened': (
      'Abgeflachtes Kopfsteinpflaster',
      'Flattened cobblestones'
    ),
    'mud': ('Schlamm', 'Mud'),
    'woodchips': ('Holzhackschnitzel', 'Wood chips'),
  };

  static const _smoothness = {
    'excellent': ('sehr gut', 'very good'),
    'good': ('gut', 'good'),
    'intermediate': ('mittelmäßig', 'intermediate'),
    'medium': ('mittelmäßig', 'intermediate'),
    'bad': ('schlecht', 'bad'),
    'very_bad': ('sehr schlecht', 'very bad'),
    'horrible': ('sehr holprig', 'very bumpy'),
    'very_horrible': ('extrem holprig', 'extremely bumpy'),
    'impassable': ('unpassierbar', 'impassable'),
  };

  static const _tracktype = {
    'grade1': ('fest', 'solid'),
    'grade2': ('überwiegend fest', 'mostly solid'),
    'grade3': ('gemischt fest und weich', 'mixed solid and soft'),
    'grade4': ('überwiegend weich', 'mostly soft'),
    'grade5': ('weich', 'soft'),
  };
}
