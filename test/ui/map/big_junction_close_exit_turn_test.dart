// Real RadlNavi response (catalog v26, 29.11.2026) over public streets:
// Pappenheimstraße straight across K7 Marsstraße/Pappenheimstraße, then right
// into Marsplatz 14 m after the reviewed exit boundary. Field test: the right
// turn was never announced, because the crossing stayed quiet until the exit
// was confirmed 8-15 m outside the area, i.e. beyond the turn.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/api/radlnavi_api.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/ui/map/voice_guidance.dart';

LatLng _at(List<LatLng> points, double distance) {
  final mx = 111320 * cos(points.first.latitude * pi / 180);
  for (var i = 0; i < points.length - 1; i++) {
    final a = points[i], b = points[i + 1];
    final dx = (b.longitude - a.longitude) * mx,
        dy = (b.latitude - a.latitude) * 111320;
    final length = sqrt(dx * dx + dy * dy);
    if (distance <= length) {
      final t = length == 0 ? 0.0 : distance / length;
      return LatLng(a.latitude + (b.latitude - a.latitude) * t,
          a.longitude + (b.longitude - a.longitude) * t);
    }
    distance -= length;
  }
  return points.last;
}

CycleRoute _route() {
  final data = jsonDecode(
      File('test/fixtures/big_junction_close_exit_turn.json')
          .readAsStringSync()) as Map<String, dynamic>;
  final waypoints = (data['waypoints'] as List)
      .map((w) => LatLng((w['location'][1] as num).toDouble(),
          (w['location'][0] as num).toDouble()))
      .toList();
  return RadlNaviApi().parseResponse(data, waypoints);
}

/// Rides the route at [speed] with one fix per second and returns the spoken
/// texts by distance along the route, plus displays shown in the junction.
({Map<double, String> spoken, List<String> displays}) _ride(
    CycleRoute route, bool english,
    {required double speed, required double accuracy, double until = 240}) {
  final voice = VoiceGuidance()..setRoute(route);
  final spoken = <double, String>{};
  final displays = <String>[];
  var time = DateTime.utc(2026, 11, 29);
  LatLng? previous;
  for (var station = 0.0; station <= until; station += speed) {
    final position = _at(route.points, station);
    time = time.add(const Duration(seconds: 1));
    voice.updateBigJunctionPosition(position,
        fixTime: time, horizontalAccuracyMeters: accuracy);
    voice.updateTravelDirection(
        position,
        previous == null ||
                const Distance().as(LengthUnit.Meter, previous, position) < 1
            ? null
            : const Distance().bearing(previous, position),
        movementStart: previous);
    previous = position;
    final display =
        voice.display(position, english: english, speedMetersPerSecond: speed);
    if (voice.inBigJunction && display != null) displays.add(display.text);
    final text =
        voice.update(position, english: english, speedMetersPerSecond: speed);
    if (text != null) spoken[station] = text;
  }
  return (spoken: spoken, displays: displays);
}

void main() {
  test('fixture: right turn lies just beyond the reviewed exit', () {
    final route = _route();
    expect(route.bigJunctions, hasLength(1));
    final junction = route.bigJunctions.single;
    expect(junction.exitDistance, closeTo(189.4, 1));
    final turn = route.maneuvers.firstWhere((m) => m.roadName == 'Marsplatz');
    // The turn itself is outside the reviewed area, not suppressed by it.
    expect(junction.contains(turn.location), isFalse);
  });

  test('leaving K7 by the Marsstraße east arm never speaks the planned turn',
      () {
    final route = _route();
    final voice = VoiceGuidance()..setRoute(route);
    final spoken = <String>[];
    var time = DateTime.utc(2026, 11, 29);
    LatLng? previous;
    void fix(LatLng position) {
      time = time.add(const Duration(seconds: 1));
      voice.updateBigJunctionPosition(position,
          fixTime: time, horizontalAccuracyMeters: 8);
      voice.updateTravelDirection(
          position,
          previous == null
              ? null
              : const Distance().bearing(previous!, position),
          movementStart: previous);
      previous = position;
      voice.display(position, english: false, speedMetersPerSecond: 4);
      final text =
          voice.update(position, english: false, speedMetersPerSecond: 4);
      if (text != null) spoken.add(text);
    }

    for (var station = 0.0; station <= 172; station += 4) {
      fix(_at(route.points, station));
    }
    expect(voice.inBigJunction, isTrue);
    // From the middle of the area east-south-east along Marsstraße.
    final middle = _at(route.points, 172);
    for (var meters = 4.0; meters <= 60; meters += 4) {
      fix(const Distance().offset(middle, meters, 112));
    }
    expect(spoken.where((t) => t.contains('Marsplatz')), isEmpty,
        reason: '$spoken');
    expect(voice.isOffRouteForRerouting(previous!), isTrue);
  });

  for (final english in [false, true]) {
    for (final (speed, accuracy) in [(4.0, 5.0), (4.0, 12.0), (6.0, 15.0)]) {
      test(
          'close turn after K7 is linked and spoken before it '
          '($english, $speed m/s, ±$accuracy m)', () {
        final route = _route();
        final result = _ride(route, english, speed: speed, accuracy: accuracy);
        final spoken = result.spoken;
        final linked = english
            ? 'Continue straight at the large junction, '
                'then immediately turn right.'
            : 'An der großen Kreuzung geradeaus fahren, danach sofort rechts.';
        expect(spoken.values.where((t) => t == linked), hasLength(2),
            reason: '$spoken');
        final turnText = english
            ? 'Turn right, onto Marsplatz here.'
            : 'Hier rechts abbiegen, auf Marsplatz.';
        final turnAt = spoken.entries
            .where((e) => e.value == turnText)
            .map((e) => e.key)
            .toList();
        expect(turnAt, hasLength(1), reason: '$spoken');
        // Spoken before reaching the turn at 203 m.
        expect(turnAt.single, lessThan(203), reason: '$spoken');
        expect(turnAt.single, greaterThanOrEqualTo(184), reason: '$spoken');
        // The display hands over to the turn inside the exit area.
        final last = result.displays.last;
        expect(last, contains(english ? 'right' : 'rechts'), reason: last);
        expect(last, isNot(contains(english ? 'junction' : 'Kreuzung')),
            reason: last);
      });
    }
  }
}
