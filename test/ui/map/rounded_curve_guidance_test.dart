import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/ui/map/voice_guidance.dart';

/// #332: production route from Arnulfstraße into Richelstraße. Its east bend
/// is drawn with several points and OSRM reports no step for it.
const _richelstrasse = [
  LatLng(48.146191, 11.534768),
  LatLng(48.145353, 11.534741),
  LatLng(48.145319, 11.534731),
  LatLng(48.145289, 11.534703),
  LatLng(48.145274, 11.534676),
  LatLng(48.145269, 11.534667),
  LatLng(48.145254, 11.534634),
  LatLng(48.145251, 11.534591),
  LatLng(48.145323, 11.533722),
  LatLng(48.145342, 11.533466),
];

/// #332: footway with "bicycle=yes"; OSRM only reports the first corner.
const _footway = [
  LatLng(48.144908, 11.530489),
  LatLng(48.144828, 11.53161),
  LatLng(48.144785, 11.532188),
  LatLng(48.144113, 11.532105),
  LatLng(48.144075, 11.532633),
  LatLng(48.143967, 11.534046),
];

String _maneuvers(List<LatLng> points,
    [List<RouteManeuver> maneuvers = const []]) {
  final guidance = VoiceGuidance()
    ..setRoute(CycleRoute(points, 200, 50, maneuvers: maneuvers));
  return guidance
      .routeDiagnostics(points.first)
      .split('maneuvers: ')
      .last
      .replaceAll(RegExp(r' at \d+ m'), '');
}

void main() {
  test('announces the rounded Richelstraße bend once, before it starts', () {
    expect(_maneuvers(_richelstrasse), 'turn/right');
    final guidance = VoiceGuidance()
      ..setRoute(CycleRoute(_richelstrasse, 200, 50));
    expect(guidance.update(const LatLng(48.14576, 11.534754), english: false),
        'Gleich rechts abbiegen.');
    expect(guidance.update(const LatLng(48.14544, 11.534744), english: false),
        'Hier rechts abbiegen.');
    expect(guidance.update(const LatLng(48.145265, 11.53442), english: false),
        isNull);
  });

  test('announces the same bend to the left in the opposite direction', () {
    expect(_maneuvers(_richelstrasse.reversed.toList()), 'turn/left');
  });

  test('announces both corners of the footway', () {
    expect(
        _maneuvers(_footway, const [
          RouteManeuver(
              location: LatLng(48.144785, 11.532188),
              type: 'turn',
              modifier: 'right'),
        ]),
        'turn/right; turn/left');
  });

  test('does not repeat a routed turn at the bend', () {
    expect(
        _maneuvers(_richelstrasse, const [
          RouteManeuver(
              location: LatLng(48.145274, 11.534676),
              type: 'turn',
              modifier: 'right'),
        ]),
        'turn/right');
  });

  test('stays silent inside a roundabout', () {
    expect(
        _maneuvers(_richelstrasse, const [
          RouteManeuver(
              location: LatLng(48.14595, 11.53476),
              type: 'roundabout',
              exit: 2),
          RouteManeuver(location: LatLng(48.145342, 11.533466), type: 'arrive'),
        ]),
        'roundabout/-');
  });

  test('stays silent on a wide bend and on a kerb offset', () {
    // 90 degrees spread over about 80 m.
    expect(
        _maneuvers(const [
          LatLng(48.1400, 11.5700),
          LatLng(48.1410, 11.5700),
          LatLng(48.14118, 11.57007),
          LatLng(48.14134, 11.57027),
          LatLng(48.14144, 11.57054),
          LatLng(48.14148, 11.57087),
          LatLng(48.14148, 11.5720),
        ]),
        'none');
    // Sideways by about 4 m, then on in the same direction.
    expect(
        _maneuvers(const [
          LatLng(48.1400, 11.5700),
          LatLng(48.1410, 11.5700),
          LatLng(48.14102, 11.57005),
          LatLng(48.1420, 11.57005),
        ]),
        'none');
  });
}
