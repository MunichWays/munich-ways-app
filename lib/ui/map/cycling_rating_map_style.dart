import 'dart:convert';

/// Layer ids of the rating lines: green, yellow and dashed red.
const kCyclingRatingComfortLayerId = 'munichways_cycling_rating_comfort';
const kCyclingRatingAcceptableLayerId = 'munichways_cycling_rating_acceptable';
const kCyclingRatingStressLayerId = 'munichways_cycling_rating_stress';

/// From this zoom yellow streets are coloured, from [kCyclingRatingStressMinZoom]
/// red main roads. Zooming out, the cycling network stays longest and the
/// main roads turn grey first: they remain for orientation, but the overview
/// must not look like a car map (#315). Green has no lower limit; the
/// OpenMapTiles data contain paths from zoom 13 (a few routes from 12) and
/// minor streets from 12, one step each.
const kCyclingRatingAcceptableMinZoom = 13.0;
const kCyclingRatingStressMinZoom = 14.0;

/// "Radkarte" (#315, stage 1): rates streets and paths of the OpenMapTiles
/// data with the MunichWays "Universalformel", as far as these tiles allow.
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
String createCyclingRatingMapStyle(String baseStyle, {required bool dark}) {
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
  layers.insertAll(anchor, [
    _ratingLayer(
      id: kCyclingRatingStressLayerId,
      minZoom: kCyclingRatingStressMinZoom,
      filter: [
        'all',
        _line,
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
      filter: ['all', _line, _rated, _comfortable],
      color: colors.green,
      opacity: colors.opacity,
    ),
  ]);
  style['layers'] = layers;
  return jsonEncode(style);
}

Map<String, dynamic> _ratingLayer({
  required String id,
  double? minZoom,
  required List<Object> filter,
  required Object color,
  required double opacity,
  bool dashed = false,
}) =>
    {
      'id': id,
      'type': 'line',
      'source': 'openmaptiles',
      'source-layer': 'transportation',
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
  const _RatingColors(this.green, this.yellow, this.red, this.opacity);
  final String green;
  final String yellow;
  final String red;
  final double opacity;
}

// The MunichWays rating colours (AppColors), yellow slightly darker to read
// on the light map.
const _lightColors = _RatingColors('#298a63', '#e6b800', '#f44336', 0.75);
const _darkColors = _RatingColors('#27f5a5', '#ffd000', '#ff6659', 0.6);
