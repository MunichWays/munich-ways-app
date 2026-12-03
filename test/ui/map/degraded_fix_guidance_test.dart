// Field test 29.11.2026, screen off: fresh Android fixes drifted 15-25 m
// beside the route while standing and lagged under a bridge. Matched
// progress froze and jumped, so turn prompts came late or described a turn
// already taken. The rider stayed on the route throughout.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/ui/map/voice_guidance.dart';

const _metersPerDegree = 111320.0;
final _start = DateTime(2026, 11, 29, 19);

LatLng _at(double north, {double east = 0}) => LatLng(
    48.14 + north / _metersPerDegree,
    11.57 + east / (_metersPerDegree * cos(48.14 * pi / 180)));

RouteManeuver _turn(double at, String modifier, {String type = 'turn'}) =>
    RouteManeuver(
        location: _at(at),
        type: type,
        modifier: modifier,
        wayType: RouteWayType.road);

/// Straight north; maneuver geometry is irrelevant for prompt timing.
CycleRoute _route(List<RouteManeuver> maneuvers) =>
    CycleRoute([_at(0), _at(300), _at(700)], 700, 200, maneuvers: maneuvers);

class _Ride {
  _Ride(this.voice, {this.observe = true});

  final VoiceGuidance voice;
  final bool observe;
  var _second = 0;
  LatLng? _previous;

  /// Spoken prompts with the true distance ridden at that moment.
  final spoken = <({double truth, String text})>[];

  void fix(double station, {double east = 0, double speed = 5, double? truth}) {
    final position = _at(station, east: east);
    final previous = _previous;
    voice.updateTravelDirection(
        position,
        previous == null || speed < 0.5
            ? null
            : const Distance().bearing(previous, position),
        movementStart: previous);
    if (observe) {
      voice.observeFix(position,
          fixTime: _start.add(Duration(seconds: _second)),
          speedMetersPerSecond: speed,
          horizontalAccuracyMeters: 11);
    }
    _second++;
    _previous = position;
    final text =
        voice.update(position, english: false, speedMetersPerSecond: speed);
    if (text != null) spoken.add((truth: truth ?? station, text: text));
  }

  void ride(double from, double to, {double speed = 5}) {
    for (var station = from; station <= to; station += speed) {
      fix(station, speed: speed);
    }
  }

  Iterable<String> get texts => spoken.map((prompt) => prompt.text);
}

void main() {
  group('standstill drift, then departure with the fix still beside', () {
    final route = _route([_turn(300, 'right'), _turn(600, 'left')]);

    void standAndDepart(_Ride ride) {
      ride.ride(0, 200);
      ride.spoken.clear();
      // Waiting at a light: the fix wanders 22 m beside the route.
      for (var i = 0; i < 20; i++) {
        ride.fix(200, east: i * 1.1, speed: 0);
      }
      expect(ride.spoken, isEmpty, reason: 'nothing while standing');
      // Riding on at 4 m/s, the fix creeps along 20 m beside the route.
      for (var k = 1; k <= 30; k++) {
        ride.fix(200 + k * 1.0, east: 20, speed: 4, truth: 200 + k * 4.0);
      }
    }

    test('the turn is announced in time from the usual speed', () {
      final ride = _Ride(VoiceGuidance()..setRoute(route));
      standAndDepart(ride);
      final now = ride.spoken.where((p) => p.text.startsWith('Hier rechts'));
      expect(now, hasLength(1));
      expect(now.single.truth, inInclusiveRange(255, 290),
          reason: 'before the real turn at 300 m');
      expect(ride.texts.where((text) => text.startsWith('In ')), isEmpty,
          reason: 'no distance prompt from a drifted fix');
      // Field test 01.12.2026: the approach carries no distance any more and
      // is spoken although the fix is beside the route.
      final approach =
          ride.spoken.where((p) => p.text.startsWith('Gleich rechts'));
      expect(approach.single.truth, lessThan(now.single.truth));
    });

    test('reproducer: the measured fix alone announces nothing in time', () {
      final ride = _Ride(VoiceGuidance()..setRoute(route), observe: false);
      standAndDepart(ride);
      expect(
          ride.texts.where((text) => text.startsWith('Hier rechts')), isEmpty);
    });
  });

  group('frozen and lagging fixes under a bridge', () {
    final route = _route([_turn(300, 'right'), _turn(600, 'left')]);

    void underBridge(_Ride ride) {
      ride.ride(0, 220);
      ride.spoken.clear();
      // The match stops while the rider continues; Android reports a low
      // speed, then fixes trail behind the rider before catching up.
      for (var k = 1; k <= 5; k++) {
        ride.fix(222, speed: 1.8, truth: 220 + k * 5.0);
      }
      var truth = 245.0;
      for (var station = 230.0; station <= 300; station += 8) {
        ride.fix(station, speed: 2, truth: truth += 5);
      }
    }

    test('no distance prompt from lagging fixes, the turn prompt remains', () {
      final ride = _Ride(VoiceGuidance()..setRoute(route));
      underBridge(ride);
      expect(ride.texts.where((text) => text.startsWith('In ')), isEmpty);
      expect(ride.texts.where((text) => text.startsWith('Hier rechts')),
          hasLength(1));
      // Field test 01.12.2026: "Gleich" instead of a distance that lagging
      // fixes make wrong, still well before the turn at 300 m.
      expect(
          ride.spoken
              .where((p) => p.text.startsWith('Gleich rechts'))
              .single
              .truth,
          inInclusiveRange(240, 275));
    });
  });

  group('closely spaced turns after a reroute', () {
    // 19:26: end of road left, right, left, right within 64 m.
    final route = _route([
      _turn(23, 'left', type: 'end of road'),
      _turn(31, 'right'),
      _turn(37, 'left'),
      _turn(64, 'right'),
    ]);

    test('the second turn keeps its prompt although prediction passed it', () {
      final ride = _Ride(VoiceGuidance()..setRoute(route));
      ride.ride(0, 45, speed: 3);
      expect(ride.spoken.map((p) => (p.truth, p.text)), [
        (0.0, 'Hier links, danach sofort rechts.'),
        (30.0, 'Hier rechts, danach sofort links.'),
        (36.0, 'Hier links, danach sofort rechts.'),
        (45.0, 'Hier rechts abbiegen.'),
      ]);
    });

    test('reproducer: without position trust the second turn is lost', () {
      final ride = _Ride(VoiceGuidance()..setRoute(route), observe: false);
      ride.ride(0, 45, speed: 3);
      expect(ride.texts, isNot(contains('Hier rechts, danach sofort links.')));
    });
  });

  group('standstill at a turn', () {
    final route = _route([_turn(300, 'right'), _turn(600, 'left')]);

    test('a prompt due by drift while waiting follows on departure', () {
      final ride = _Ride(VoiceGuidance()..setRoute(route));
      ride.ride(0, 260);
      ride.spoken.clear();
      ride.fix(266, speed: 0.3);
      ride.fix(268, speed: 0);
      // Drift forward while standing.
      ride.fix(290, speed: 0, truth: 268);
      ride.fix(291, speed: 0, truth: 268);
      expect(ride.spoken, isEmpty);
      ride.fix(292, speed: 2, truth: 270);
      expect(ride.texts, ['Hier rechts abbiegen.']);
    });
  });

  group('announcement right after a new route', () {
    final route = _route([_turn(30, 'right'), _turn(600, 'left')]);

    test('a first turn 15-25 m ahead is named at once', () {
      final voice = VoiceGuidance()..setRoute(route);
      final position = _at(2);
      voice.updateTravelDirection(position, 0, movementStart: _at(0));
      voice.observeFix(position,
          fixTime: _start,
          speedMetersPerSecond: 3,
          horizontalAccuracyMeters: 8);
      expect(
          voice.announceCurrentManeuver(position,
              english: false, speedMetersPerSecond: 3, announceCloseTurn: true),
          startsWith('Gleich rechts'));
    });

    test('other automatic announcements keep omitting it', () {
      final voice = VoiceGuidance()..setRoute(route);
      final position = _at(2);
      expect(
          voice.announceCurrentManeuver(position,
              english: false, speedMetersPerSecond: 3),
          isNull);
    });
  });

  group('approach without a distance (field test 01.12.2026)', () {
    final route = _route([_turn(300, 'right'), _turn(600, 'left')]);

    test('a fix 14 m beside the route still gets the approach', () {
      // 18:00, Hermann-Schmid-Straße: one fix 14 m beside the route
      // suppressed the approach until its window had passed.
      final ride = _Ride(VoiceGuidance()..setRoute(route));
      ride.ride(0, 200);
      ride.spoken.clear();
      for (var station = 205.0; station <= 300; station += 5) {
        ride.fix(station, east: station == 235 ? 14 : 3);
      }
      final approach =
          ride.spoken.where((p) => p.text == 'Gleich rechts abbiegen.');
      expect(approach.single.truth, inInclusiveRange(225, 260));
      expect(ride.texts, contains('Hier rechts abbiegen.'));
    });

    test('a jump past the 40-60 m window still gets the approach', () {
      // 08:29, Schyrenstraße: a lagging fix jumped to 39 m before the turn.
      final ride = _Ride(VoiceGuidance()..setRoute(route));
      ride.ride(0, 150);
      ride.spoken.clear();
      ride.fix(261, speed: 4.4);
      expect(ride.texts, ['Gleich rechts abbiegen.']);
      for (var station = 265.0; station <= 300; station += 4.4) {
        ride.fix(station, speed: 4.4);
      }
      expect(ride.texts.last, 'Hier rechts abbiegen.');
    });
  });
}
