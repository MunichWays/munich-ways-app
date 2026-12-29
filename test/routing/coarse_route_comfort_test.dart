import 'package:flutter_test/flutter_test.dart';
import 'package:munich_ways/routing/coarse_route_comfort.dart';

const _header = [
  'Longitude',
  'Latitude',
  'Elevation',
  'Distance',
  'CostPerKm',
  'ElevCost',
  'TurnCost',
  'NodeCost',
  'InitialCost',
  'WayTags',
  'NodeTags',
  'Time',
  'Energy',
];

List<Object> _row(int distance, String wayTags) => [
      '0',
      '0',
      '0',
      '$distance',
      '0',
      '0',
      '0',
      '0',
      '0',
      wayTags,
      '',
      '0',
      '0'
    ];

Map<String, String> _tags(String text) => {
      for (final tag in text.split(' '))
        tag.split('=').first: tag.split('=').last,
    };

String? _rate(String tags) => coarseWayRating(_tags(tags));

void main() {
  test('rates ways with the stage 1 rules of the Radkarte', () {
    expect(_rate('highway=cycleway surface=asphalt'), 'green');
    expect(_rate('highway=path bicycle=designated'), 'green');
    expect(_rate('highway=footway bicycle=yes surface=sett'), 'green');
    expect(_rate('highway=track surface=gravel'), 'yellow');
    expect(_rate('highway=residential surface=asphalt'), 'yellow');
    expect(_rate('highway=service'), 'yellow');
    expect(_rate('highway=unclassified surface=dirt'), 'red');
    expect(_rate('highway=secondary surface=asphalt'), 'red');
    expect(_rate('highway=primary_link'), 'red');
    // Closed to bicycles: nearly always a cycle track beside.
    expect(_rate('highway=primary bicycle=no'), 'red');
    // One-way cycle paths are sidepaths, like the main road beside them.
    expect(_rate('highway=cycleway oneway=yes'), 'red');
    // Crossings cross a street or railway: not green.
    expect(_rate('highway=footway footway=crossing bicycle=yes'), 'yellow');
    expect(_rate('highway=cycleway cycleway=crossing'), 'yellow');
    expect(_rate('highway=footway footway=crossing'), isNull);
  });

  test('leaves ways unrated that the map leaves uncoloured', () {
    expect(_rate('highway=trunk'), isNull);
    expect(_rate('highway=footway'), isNull);
    expect(_rate('highway=steps bicycle=yes'), isNull);
    expect(_rate('highway=residential bicycle=dismount'), isNull);
    expect(_rate('highway=service service=driveway'), isNull);
    expect(_rate('highway=track access=private'), isNull);
    expect(_rate('highway=track access=no bicycle=yes'), 'green');
    expect(_rate('route=ferry'), isNull);
  });

  test('aggregates like the RadlNavi backend', () {
    final comfort = coarseRouteComfort([
      _header,
      _row(500, 'highway=cycleway surface=asphalt'),
      _row(300, 'highway=residential surface=asphalt'),
      _row(100, 'highway=secondary'),
      _row(100, 'highway=footway'),
    ])!;

    expect(comfort.estimated, isTrue);
    expect(comfort.coverage, 90);
    expect(comfort.sufficientCoverage, isTrue);
    // (500 * 100 + 300 * 70 + 100 * 35) / 900 = 82.8
    expect(comfort.index, 83);
    expect(comfort.distribution.green, 50);
    expect(comfort.distribution.yellow, 30);
    expect(comfort.distribution.red, 10);
    expect(comfort.distribution.black, 0);
    expect(comfort.distribution.unrated, 10);
  });

  test('no index below 70 % rated, nothing without usable messages', () {
    final comfort = coarseRouteComfort([
      _header,
      _row(600, 'highway=footway'),
      _row(400, 'highway=cycleway'),
    ])!;
    expect(comfort.coverage, 40);
    expect(comfort.sufficientCoverage, isFalse);
    expect(comfort.index, isNull);

    expect(coarseRouteComfort(null), isNull);
    expect(coarseRouteComfort([_header]), isNull);
    expect(
        coarseRouteComfort([
          ['Distance'],
          ['5']
        ]),
        isNull);
    expect(coarseRouteComfort([_header, _row(0, 'highway=cycleway')]), isNull);
  });

  test('percentages always add up to 100', () {
    final comfort = coarseRouteComfort([
      _header,
      _row(1, 'highway=cycleway'),
      _row(1, 'highway=residential'),
      _row(1, 'highway=primary'),
    ])!;
    final d = comfort.distribution;
    expect(d.black + d.red + d.yellow + d.green + d.unrated, 100);
  });
}
