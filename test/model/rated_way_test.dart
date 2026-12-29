import 'package:flutter_test/flutter_test.dart';
import 'package:munich_ways/model/rated_way.dart';

List<String>? _lines(String reason,
    {RatedWaySource source = RatedWaySource.formula, bool english = false}) {
  final way = RatedWay(rating: 1, source: source, reason: reason);
  return explainRatedWay(way, english: english)
      ?.map((line) => line.steps == null
          ? line.text
          : '${line.text} → ${ratingStepLabel(line.steps!, english: english)}')
      .toList();
}

void main() {
  // Same cases as RadlNavi frontend/src/ratingReason.test.ts.
  test('formula reasons become a starting point and steps', () {
    expect(_lines('path 2 | surface=gravel -1 | width=1.5 -1'), [
      'Ausgangswert: Weg ohne Autoverkehr – Grün',
      'Oberfläche: Schotter → eine Stufe schlechter',
      'Breite: 1,5 Meter → eine Stufe schlechter',
    ]);
    expect(
        _lines('sidepath of main road -1 | cycleway:width=0.8 -1 | '
            'sidepath at least red'),
        [
          'Ausgangswert: Radweg neben einer Hauptstraße – Rot',
          'Breite des Radwegs: 0,8 Meter → eine Stufe schlechter',
          'Radwege neben Straßen werden höchstens bis Rot abgewertet',
        ]);
    expect(
        _lines('residential 1 | tram rails -1 | maxspeed 50 + bus route -1'), [
      'Ausgangswert: Wohnstraße – Gelb',
      'Straßenbahngleise auf der Fahrbahn → eine Stufe schlechter',
      'Tempo 50 und Buslinie → eine Stufe schlechter',
    ]);
    expect(_lines('crossing 1'),
        ['Ausgangswert: Querung einer Straße oder Bahnlinie – Gelb']);
    expect(_lines('crossing of main road -1'),
        ['Ausgangswert: Querung einer Hauptstraße – Rot']);
    expect(_lines('main road, worse side -2'), [
      'Ausgangswert: Hauptstraße ohne Radfahrstreifen oder Radweg (ein '
          'Schutzstreifen reicht nicht: Lücke im Radnetz); maßgeblich ist die '
          'schlechtere Straßenseite – Schwarz',
    ]);
    expect(_lines('oneway main road -1')?.first,
        'Ausgangswert: Hauptstraße mit Radfahrstreifen oder Radweg – Rot');
    expect(_lines('service without motor vehicles 2')?.first,
        contains('ohne Kfz-Verkehr – Grün'));
    expect(_lines('path 2 | smoothness=bad -2')?[1],
        endsWith('→ 2 Stufen schlechter'));
    expect(_lines('path 2 | something new +1')?[1],
        'something new → eine Stufe besser');
    expect(_lines('track 2 | tracktype=grade5 -3'), [
      'Ausgangswert: Wirtschaftsweg – Grün',
      'Wegzustand: grade5, weich → 3 Stufen schlechter',
    ]);
    expect(
        _lines('track 2 | track without surface details -1')?[1],
        'Keine Angaben zu Ebenheit, Wegzustand oder Oberfläche → eine Stufe '
        'schlechter');
    expect(_lines('residential 1 | smoothness=good +0'), [
      'Ausgangswert: Wohnstraße – Gelb',
      'Ebenheit: gut → keine Änderung',
    ]);
    expect(_lines('track 2 | surface=asphalt +0')?[1],
        'Oberfläche: Asphalt → keine Änderung');
  });

  test('class:bicycle, missing and unknown reasons', () {
    expect(_lines('class:bicycle=-1', source: RatedWaySource.osmRatingLevel), [
      'Die OSM-Gemeinschaft hat diesen Weg bewertet: class:bicycle = -1. '
          'Das hat Vorrang vor der Formel.',
    ]);
    expect(
        explainRatedWay(
            const RatedWay(rating: 1, source: RatedWaySource.formula),
            english: false),
        isNull);
    expect(_lines('garbage'), isNull);
  });

  test('English', () {
    expect(_lines('path 2 | surface=gravel -1 | width=1.5 -1', english: true), [
      'Starting point: Path without motor traffic – Green',
      'Surface: Gravel → one step worse',
      'Width: 1.5 m → one step worse',
    ]);
  });

  test('reads a feature of the RadlNavi rating tiles', () {
    final way = RatedWay.fromFeature({
      'id': 4438181,
      'properties': {
        'rating': 1,
        'source': 'formel',
        'reason': 'residential 1 | smoothness=good +0',
      },
    })!;
    expect(way.rating, 1);
    expect(way.source, RatedWaySource.formula);
    expect(way.osmId, 4438181);
    expect(way.reason, 'residential 1 | smoothness=good +0');

    final level = RatedWay.fromFeature({
      'id': '17',
      'properties': {'rating': -2.0, 'source': 'munichways'},
    })!;
    expect(level.rating, -2);
    expect(level.source, RatedWaySource.osmRatingLevel);
    expect(level.osmId, 17);
    expect(level.reason, isNull);

    expect(
        RatedWay.fromFeature({
          'properties': {'rating': 0, 'source': 'formel'},
        }),
        isNull);
    expect(RatedWay.fromFeature({'id': 1}), isNull);
  });

  test('rates stage-1 features outside Bavaria by type of way', () {
    RatedWay coarse(Map<String, Object> properties) =>
        RatedWay.fromFeature({'properties': properties})!;
    List<String> lines(RatedWay way) => explainRatedWay(way, english: false)!
        .map((line) => line.steps == null
            ? line.text
            : '${line.text} → '
                '${ratingStepLabel(line.steps!, english: false)}')
        .toList();

    final cyclePath = coarse({'class': 'path', 'subclass': 'cycleway'});
    expect(cyclePath.rating, 2);
    expect(cyclePath.source, RatedWaySource.coarse);
    expect(cyclePath.osmId, isNull);
    expect(lines(cyclePath), ['Ausgangswert: Radweg – Grün']);

    final unpavedTrack = coarse({'class': 'track', 'surface': 'unpaved'});
    expect(unpavedTrack.rating, 1);
    expect(lines(unpavedTrack), [
      'Ausgangswert: Feld- oder Waldweg – Grün',
      'Oberfläche: unbefestigt → eine Stufe schlechter',
    ]);

    expect(coarse({'class': 'minor'}).rating, 1);
    expect(coarse({'class': 'minor', 'surface': 'unpaved'}).rating, -1);

    final mainRoad = coarse({'class': 'primary', 'surface': 'unpaved'});
    expect(mainRoad.rating, -1);
    expect(lines(mainRoad), [
      'Ausgangswert: Haupt- oder Durchgangsstraße – Rot',
    ]);

    expect(
        RatedWay.fromFeature({
          'properties': {'class': 'motorway'},
        }),
        isNull);
  });

  test('picks the line nearest to the long press', () {
    Map<String, Object> line(String name, List<List<double>> coordinates) => {
          'properties': {'name': name},
          'geometry': {'type': 'LineString', 'coordinates': coordinates},
        };
    final features = [
      {
        'properties': {},
        'geometry': {
          'type': 'Point',
          'coordinates': [0, 0]
        }
      },
      line('north', [
        [11.5740, 48.1372],
        [11.5760, 48.1372],
      ]),
      line('south', [
        [11.5740, 48.13705],
        [11.5760, 48.13705],
      ]),
      {
        'properties': {'name': 'multi far'},
        'geometry': {
          'type': 'MultiLineString',
          'coordinates': [
            [
              [11.5740, 48.1380],
              [11.5760, 48.1380],
            ],
          ],
        },
      },
      {
        'properties': {},
        'geometry': {'type': 'LineString', 'coordinates': 1}
      },
    ];
    final nearest = nearestLineFeature(features, 48.1370, 11.5750);
    expect((nearest!['properties'] as Map)['name'], 'south');
    expect(nearestLineFeature(const [], 48.137, 11.575), isNull);
  });
}
