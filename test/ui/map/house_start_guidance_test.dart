import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/api/radlnavi_api.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/ui/map/voice_guidance.dart';

/// #338: production route from inside a building near Agnes-Bernauer-Straße
/// to Friedenheimer Brücke. It starts with 36 m of pushing.
CycleRoute _houseStart() => RadlNaviApi().parseResponse(
    jsonDecode(File('test/fixtures/agnes_bernauer_house_start_route.json')
        .readAsStringSync()) as Map<String, dynamic>,
    const [LatLng(48.13891, 11.510981), LatLng(48.144032, 11.519775)]);

LatLng _along(List<LatLng> points, double target) {
  const distance = Distance(roundResult: false);
  var travelled = 0.0;
  for (var i = 1; i < points.length; i++) {
    final length = distance.distance(points[i - 1], points[i]);
    if (travelled + length >= target) {
      return distance.offset(points[i - 1], target - travelled,
          distance.bearing(points[i - 1], points[i]));
    }
    travelled += length;
  }
  return points.last;
}

Map<String, dynamic> _step(String mode, String type, List<List<double>> points,
        {String name = '', String? wayClass}) =>
    {
      'name': name,
      'mode': mode,
      'distance': 50,
      'duration': 20,
      'geometry': {'type': 'LineString', 'coordinates': points},
      'maneuver': {
        'type': type,
        if (type != 'arrive') 'modifier': 'straight',
        'location': points.first,
      },
      'intersections': [
        {
          'location': points.first,
          if (wayClass != null) 'classes': [wayClass]
        }
      ],
    };

/// 50 m of pushing to the north, then the ridden street via [next].
RouteManeuver _joint(List<double> next, {String? wayClass, String name = ''}) {
  const start = [11.57, 48.14], joint = [11.57, 48.1405];
  return RadlNaviApi().parseResponse({
    'routes': [
      {
        'distance': 100,
        'duration': 40,
        'geometry': {
          'type': 'LineString',
          'coordinates': [start, joint, next]
        },
        'legs': [
          {
            'steps': [
              _step('pushing bike', 'depart', [start, joint]),
              _step('cycling', 'notification', [joint, next],
                  wayClass: wayClass, name: name),
              _step('cycling', 'arrive', [next, next]),
            ]
          }
        ]
      }
    ]
  }, [
    const LatLng(48.14, 11.57),
    LatLng(next[1], next[0])
  ]).maneuvers[1];
}

void main() {
  test('start preview names the first turn instead of the far junction', () {
    final guidance = VoiceGuidance()..setRoute(_houseStart());
    expect(guidance.startPreview(english: false),
        'Gleich rechts abbiegen auf Radweg, danach links abbiegen.');
    expect(guidance.startPreview(english: true),
        'Shortly, turn right onto the cycle path, then turn left.');
  });

  test('riding from the house announces every turn in order', () {
    final route = _houseStart();
    final guidance = VoiceGuidance()..setRoute(route);
    final spoken = <String>[];
    for (var meters = 0.0; meters < 780; meters += 4) {
      final text = guidance.update(_along(route.points, meters),
          english: false, speedMetersPerSecond: 4);
      if (text != null) spoken.add(text);
    }
    expect(spoken, [
      // The start preview has already covered the approach.
      'Hier rechts abbiegen, auf Radweg.',
      'Gleich links abbiegen.',
      'Hier links abbiegen.',
      'An der großen Kreuzung geradeaus fahren.',
      'An der großen Kreuzung geradeaus fahren.',
    ]);
  });

  test('a joint after pushing gets its real direction', () {
    final right = _joint([11.571, 48.1405],
        wayClass: 'road', name: 'Friedenheimer Straße');
    expect((right.type, right.modifier), ('turn', 'right'));
    expect(VoiceGuidance.formatManeuver(right, english: false, now: true),
        'Hier rechts abbiegen, in Friedenheimer Straße.');
    final left = _joint([11.569, 48.1405]);
    expect((left.type, left.modifier), ('turn', 'left'));
    final back = _joint([11.5702, 48.1401]);
    expect((back.type, back.modifier), ('turn', 'sharp right'));
  });

  test('a straight joint after pushing stays silent', () {
    final straight = _joint([11.5701, 48.141], wayClass: 'cycleway');
    expect((straight.type, straight.modifier), ('notification', 'straight'));
    expect(straight.enteringWayType, isNull);
  });

  test('names the following road unless the turns are very close', () {
    String now(double second) {
      LatLng at(double m) => LatLng(48.14 + m / 111320, 11.57);
      final guidance = VoiceGuidance()
        ..setRoute(CycleRoute([at(0), at(1000)], 1000, 300,
            maneuvers: [
              RouteManeuver(location: at(100), type: 'turn', modifier: 'right'),
              RouteManeuver(
                  location: at(second),
                  type: 'turn',
                  modifier: 'left',
                  roadName: 'Schulstraße',
                  wayType: RouteWayType.road),
            ]));
      return guidance.update(at(95), english: false)!;
    }

    expect(now(160), 'Hier rechts abbiegen, danach links, in Schulstraße.');
    expect(now(120), 'Hier rechts, danach sofort links.');
  });
}
