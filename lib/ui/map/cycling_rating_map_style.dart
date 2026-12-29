import 'dart:convert';

import 'package:munich_ways/ui/map/bavaria_outline.dart';

/// Layer ids of the stage-1 rating lines (outside Bavaria): green, yellow and
/// dashed red.
const kCyclingRatingComfortLayerId = 'munichways_cycling_rating_comfort';
const kCyclingRatingAcceptableLayerId = 'munichways_cycling_rating_acceptable';
const kCyclingRatingStressLayerId = 'munichways_cycling_rating_stress';

/// RadlNavi rating tiles (#320, RadlNavi #57 stage 2): every street and path in
/// Bavaria rated with `class:bicycle` or the MunichWays formula, rebuilt
/// weekly with the routing. Test builds may point to other tiles with
/// `--dart-define=RADLNAVI_RATING_TILES_URL=…`.
const kRadlNaviRatingTilesUrl = String.fromEnvironment(
  'RADLNAVI_RATING_TILES_URL',
  defaultValue: 'https://storage.googleapis.com/munichways-radlnavi-prod-tiles/'
      'cycling-rating.pmtiles',
);
const kRadlNaviRatingSourceId = 'munichways_rating';

/// RadlNavi page that explains the colours of the cycling map.
const kRatingFormulaPageUrl = 'https://radlnavi.munichways.de/formel/';

/// Its English version, with the same section anchors.
const kRatingFormulaPageUrlEnglish =
    'https://radlnavi.munichways.de/formel/en/';

/// The formula page in the app language.
String ratingFormulaPageUrl({required bool english}) =>
    english ? kRatingFormulaPageUrlEnglish : kRatingFormulaPageUrl;

/// Vector layer in the tiles; each line has `rating` 2 (green), 1 (yellow),
/// -1 (red) or -2 (black: a gap in the network) and `source`.
const kRadlNaviRatingSourceLayer = 'cycling_rating';

/// Layer ids of the tile lines, drawn in this order (green on top).
const kRadlNaviRatingGapLayerId = 'munichways_rating_gap';
const kRadlNaviRatingStressLayerId = 'munichways_rating_stress';
const kRadlNaviRatingAcceptableLayerId = 'munichways_rating_acceptable';
const kRadlNaviRatingComfortLayerId = 'munichways_rating_comfort';

/// From this zoom yellow streets are coloured, from [kCyclingRatingStressMinZoom]
/// red main roads. Zooming out, the cycling network stays longest and the
/// main roads turn grey first: they remain for orientation, but the overview
/// must not look like a car map (#315). Green has no lower limit; the
/// OpenMapTiles data contain paths from zoom 13 (a few routes from 12) and
/// minor streets from 12, one step each.
const kCyclingRatingAcceptableMinZoom = 13.0;
const kCyclingRatingStressMinZoom = 14.0;

/// "Radkarte": in Bavaria the RadlNavi rating tiles (#320, see
/// [kRadlNaviRatingTilesUrl]), outside the coarse stage 1 (#315) below, as in
/// RadlNavi (frontend/src/coarseRatingStyle.ts). The tiles keep long stretches
/// only when zoomed out (black first, green last) and contain every way from
/// zoom 13; MapLibre scales zoom 14 beyond.
///
/// Stage 1 rates streets and paths of the OpenMapTiles data with the
/// MunichWays "Universalformel", as far as these tiles allow.
///
/// - green: cycle paths, paths open to bicycles, tracks
/// - yellow: residential, minor and service streets (also Fahrradstraßen)
/// - red: primary, secondary and tertiary roads, whose cycle lanes the tiles
///   do not contain, also with `bicycle=use_sidepath`, and with
///   `bicycle=no` outside tunnels: in Munich 92 % of them have a one-way
///   cycle track beside (see below)
/// - unpaved is one level worse; motorways, trunks, ways closed to bicycles,
///   steps, driveways and parking aisles stay uncoloured.
/// - One-way cycle paths stay uncoloured: in the tiles they are nearly always
///   sidepaths (checked in Munich: 99 % beside a street, 85-90 % beside a
///   main road). The street beside them carries the colour, so a main road
///   with cycle tracks reads red, symbolically, as decided in #315: a main
///   road is more stressful than a minor street even with a cycle track.
///   Two-way sidepaths cannot be told apart from independent paths here.
///
/// Zooming out, red disappears first and green last.
///
/// Thin lines sit above the road fills and below buildings, labels and the
/// app overlays. They stay narrower than the MunichWays network casing, so a
/// MunichWays rating (`class:bicycle`) covers the computed colour completely.
/// The yellow minor-street tint and the petrol paved highlights of the
/// standard map are hidden, so colour carries only the rating.
///
/// [tilesUrl] is [kRadlNaviRatingTilesUrl], with the file version from
/// `RatingTilesVersion` when known.
String createCyclingRatingMapStyle(
  String baseStyle, {
  required bool dark,
  String tilesUrl = kRadlNaviRatingTilesUrl,
}) {
  final style = jsonDecode(baseStyle) as Map<String, dynamic>;
  final layers = (style['layers'] as List).cast<Map<String, dynamic>>();
  for (final layer in layers) {
    final id = layer['id'] as String? ?? '';
    if (id.endsWith('_minor_street') ||
        id.endsWith('_paved_cycle') ||
        id.endsWith('_paved_track')) {
      final layout =
          (layer['layout'] as Map<String, dynamic>?) ?? <String, dynamic>{};
      layout['visibility'] = 'none';
      layer['layout'] = layout;
    }
  }
  final anchor = layers.indexWhere((layer) => layer['id'] == 'building');
  if (anchor < 0) throw const FormatException('Missing building layer');
  final colors = dark ? _darkColors : _lightColors;
  final sources = style['sources'] as Map<String, dynamic>;
  sources[kRadlNaviRatingSourceId] = {
    'type': 'vector',
    'url': 'pmtiles://$tilesUrl',
  };
  layers.insertAll(anchor, [
    _ratingLayer(
      id: kCyclingRatingStressLayerId,
      minZoom: kCyclingRatingStressMinZoom,
      filter: [
        'all',
        _line,
        _outsideBavaria,
        _rated,
        ['!', _quiet],
      ],
      color: colors.red,
      opacity: colors.opacity,
      dashed: true,
    ),
    _ratingLayer(
      id: kCyclingRatingAcceptableLayerId,
      minZoom: kCyclingRatingAcceptableMinZoom,
      filter: [
        'all',
        _line,
        _outsideBavaria,
        _rated,
        _quiet,
        ['!', _comfortable],
      ],
      color: colors.yellow,
      opacity: colors.opacity,
    ),
    // Last, so a cycle path is drawn above a street it crosses.
    _ratingLayer(
      id: kCyclingRatingComfortLayerId,
      filter: ['all', _line, _outsideBavaria, _rated, _comfortable],
      color: colors.green,
      opacity: colors.opacity,
    ),
    for (final (id, rating, color) in [
      (kRadlNaviRatingGapLayerId, -2, colors.black),
      (kRadlNaviRatingStressLayerId, -1, colors.red),
      (kRadlNaviRatingAcceptableLayerId, 1, colors.yellow),
      (kRadlNaviRatingComfortLayerId, 2, colors.green),
    ])
      _ratingLayer(
        id: id,
        source: kRadlNaviRatingSourceId,
        sourceLayer: kRadlNaviRatingSourceLayer,
        filter: [
          '==',
          ['get', 'rating'],
          rating,
        ],
        color: color,
        opacity: colors.opacity,
        dashed: rating < 0,
      ),
  ]);
  style['layers'] = layers;
  return jsonEncode(style);
}

Map<String, dynamic> _ratingLayer({
  required String id,
  String source = 'openmaptiles',
  String sourceLayer = 'transportation',
  double? minZoom,
  required List<Object> filter,
  required Object color,
  required double opacity,
  bool dashed = false,
}) =>
    {
      'id': id,
      'type': 'line',
      'source': source,
      'source-layer': sourceLayer,
      if (minZoom != null) 'minzoom': minZoom,
      'filter': filter,
      'layout': {'line-cap': dashed ? 'butt' : 'round', 'line-join': 'round'},
      'paint': {
        'line-color': color,
        'line-opacity': opacity,
        // At most the MunichWays network casing (3.2 / 4.5 / 5.5 px).
        'line-width': const [
          'interpolate',
          ['linear'],
          ['zoom'],
          11,
          1.2,
          14,
          2.0,
          17,
          3.2,
          20,
          4.5,
        ],
        if (dashed) 'line-dasharray': const [2, 1.5],
      },
    };

/// Stage 1 only where the rating tiles do not reach.
const _outsideBavaria = [
  '!',
  ['within', kBavariaOutline],
];

const _line = [
  'match',
  ['geometry-type'],
  ['LineString', 'MultiLineString'],
  true,
  false,
];

const _bicycleAllowed = [
  'match',
  [
    'to-string',
    ['get', 'bicycle']
  ],
  ['yes', 'designated', 'permissive'],
  true,
  false,
];

const _paved = [
  '!=',
  ['get', 'surface'],
  'unpaved',
];

/// Green: paved paths and tracks.
const _comfortable = ['all', _noMotorTraffic, _paved];

/// class path (cycleway, or open to bicycles) and track.
const _noMotorTraffic = [
  'match',
  [
    'to-string',
    ['get', 'class']
  ],
  ['path', 'track'],
  true,
  false,
];

const _minorStreet = [
  'match',
  [
    'to-string',
    ['get', 'class']
  ],
  ['minor', 'service'],
  true,
  false,
];

/// Green or yellow; everything else that is rated is red.
const _quiet = [
  'any',
  _noMotorTraffic,
  [
    'all',
    _minorStreet,
    _paved,
  ],
];

const _rated = [
  'all',
  ['!', _oneWayPath],
  [
    'match',
    [
      'to-string',
      ['get', 'class']
    ],
    ['path', 'track', 'minor', 'service', 'primary', 'secondary', 'tertiary'],
    true,
    false,
  ],
  [
    'any',
    [
      '!',
      [
        'match',
        [
          'to-string',
          ['get', 'bicycle']
        ],
        ['no', 'dismount'],
        true,
        false,
      ],
    ],
    _mainRoadWithoutBicycles,
  ],
  [
    'any',
    [
      '!=',
      ['get', 'access'],
      'no',
    ],
    _bicycleAllowed,
  ],
  [
    '!',
    [
      'all',
      [
        '==',
        ['get', 'class'],
        'service',
      ],
      [
        'match',
        [
          'to-string',
          ['get', 'service']
        ],
        ['driveway', 'parking_aisle'],
        true,
        false,
      ],
    ],
  ],
  [
    'any',
    [
      '!=',
      ['get', 'class'],
      'path',
    ],
    [
      '==',
      ['get', 'subclass'],
      'cycleway',
    ],
    [
      'all',
      _bicycleAllowed,
      [
        '!=',
        ['get', 'subclass'],
        'steps',
      ],
    ],
  ],
];

/// A main road closed to bicycles outside a tunnel, nearly always with a
/// cycle track beside; see [createCyclingRatingMapStyle].
const _mainRoadWithoutBicycles = [
  'all',
  [
    'match',
    [
      'to-string',
      ['get', 'class']
    ],
    ['primary', 'secondary', 'tertiary'],
    true,
    false,
  ],
  [
    '==',
    ['get', 'bicycle'],
    'no',
  ],
  [
    '!=',
    ['get', 'brunnel'],
    'tunnel',
  ],
];

/// A one-way path; see [createCyclingRatingMapStyle].
const _oneWayPath = [
  'all',
  [
    '==',
    ['get', 'class'],
    'path',
  ],
  [
    'match',
    [
      'to-string',
      ['get', 'oneway']
    ],
    ['1', '-1'],
    true,
    false,
  ],
];

class _RatingColors {
  const _RatingColors(
      this.green, this.yellow, this.red, this.black, this.opacity);
  final String green;
  final String yellow;
  final String red;
  final String black;
  final double opacity;
}

// The MunichWays rating colours (AppColors), yellow slightly darker to read
// on the light map. Black is dark grey as in RadlNavi (pure black dominated
// the map); at night a light grey, as black would vanish on the dark map.
const _lightColors =
    _RatingColors('#298a63', '#e6b800', '#f44336', '#4d4d4d', 0.75);
const _darkColors =
    _RatingColors('#27f5a5', '#ffd000', '#ff6659', '#b0b0b0', 0.6);

/// The colour a rating (2, 1, -1, -2) has on the Radkarte, as ARGB, so the
/// details of a way show the same colour as its line.
int cyclingRatingColorValue(int rating, {required bool dark}) {
  final colors = dark ? _darkColors : _lightColors;
  final hex = switch (rating) {
    2 => colors.green,
    1 => colors.yellow,
    -1 => colors.red,
    _ => colors.black,
  };
  return 0xFF000000 | int.parse(hex.substring(1), radix: 16);
}
