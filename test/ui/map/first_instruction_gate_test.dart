import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/ui/map/first_instruction_gate.dart';
import 'package:munich_ways/ui/map/voice_guidance.dart';

const _metersPerDegree = 111320.0;

LatLng _north(double meters, {double east = 0}) => LatLng(
    48.14 + meters / _metersPerDegree,
    11.57 + east / (_metersPerDegree * 0.667));

/// North for 300 m, then a right turn.
CycleRoute _route() => CycleRoute(
      [const LatLng(48.14, 11.57), _north(300), _north(300, east: 300)],
      600,
      150,
      maneuvers: [
        RouteManeuver(
            location: _north(300),
            type: 'turn',
            modifier: 'right',
            roadName: 'Laimer Straße',
            wayType: RouteWayType.road),
      ],
    );

final _start = DateTime(2026, 11, 30, 17, 55, 48);

FirstInstructionDecision _evaluate(
  FirstInstructionGate gate, {
  int second = 0,
  bool consistent = true,
  bool stationary = false,
  bool wrongDirection = false,
  double? deviation = 5,
  double? nextManeuver = 190,
}) =>
    gate.evaluate(
      now: _start.add(Duration(seconds: second)),
      positionConsistent: consistent,
      stationary: stationary,
      wrongDirection: wrongDirection,
      directionDeviation: deviation,
      nextManeuverMeters: nextManeuver,
    );

void main() {
  test('without a recalculation the instruction is spoken as before', () {
    final gate = FirstInstructionGate();
    final decision = _evaluate(gate, consistent: false, deviation: null);
    expect(decision.action, FirstInstructionAction.announce);
    expect(decision.note, isNull);
  });

  test('a fitting direction is spoken at once', () {
    final gate = FirstInstructionGate()..start(_start);
    final decision = _evaluate(gate, deviation: 12);
    expect(decision.action, FirstInstructionAction.announce);
    expect(decision.note, 'spoken, direction 12 deg');
    expect(gate.pending, isFalse);
  });

  test('an inconsistent position waits until it is consistent again', () {
    // Field test 30.11.2026, 17:55: the new route was announced, then the
    // rider entered the underpass.
    final gate = FirstInstructionGate()..start(_start);
    final first = _evaluate(gate, consistent: false);
    expect(first.action, FirstInstructionAction.wait);
    expect(first.note, 'waits: position inconsistent');
    final second = _evaluate(gate, second: 1, consistent: false);
    expect(second.action, FirstInstructionAction.wait);
    expect(second.note, isNull, reason: 'logged once per reason');
    final spoken = _evaluate(gate, second: 6, deviation: 8);
    expect(spoken.action, FirstInstructionAction.announce);
    expect(spoken.note, 'spoken after 6 s, direction 8 deg');
  });

  test('riding across the new route waits, then turning onto it speaks', () {
    final gate = FirstInstructionGate()..start(_start);
    final across = _evaluate(gate, deviation: 95);
    expect(across.action, FirstInstructionAction.wait);
    expect(across.note, 'waits: direction 95 deg off the route');
    expect(_evaluate(gate, second: 4, deviation: 20).action,
        FirstInstructionAction.announce);
  });

  test('a direction that never fits drops the instruction after 15 s', () {
    final gate = FirstInstructionGate()..start(_start);
    for (var second = 0; second < 15; second++) {
      expect(_evaluate(gate, second: second, deviation: 90).action,
          FirstInstructionAction.wait);
    }
    final dropped = _evaluate(gate, second: 15, deviation: 90);
    expect(dropped.action, FirstInstructionAction.skip);
    expect(dropped.note, 'skipped after 15 s, direction 90 deg off the route');
    expect(gate.pending, isFalse);
  });

  test('an inconsistent position for 15 s drops the instruction', () {
    final gate = FirstInstructionGate()..start(_start);
    _evaluate(gate, consistent: false);
    expect(_evaluate(gate, second: 15, consistent: false).action,
        FirstInstructionAction.skip);
  });

  test('an unknown direction waits, then speaks after 15 s', () {
    final gate = FirstInstructionGate()..start(_start);
    expect(_evaluate(gate, deviation: null).note, 'waits: direction unknown');
    final spoken = _evaluate(gate, second: 15, deviation: null);
    expect(spoken.action, FirstInstructionAction.announce);
    expect(spoken.note, 'spoken after 15 s, direction still unknown');
  });

  test('a wrong direction is spoken at once, even when inconsistent', () {
    final gate = FirstInstructionGate()..start(_start);
    final decision = _evaluate(gate,
        wrongDirection: true, consistent: false, deviation: 170);
    expect(decision.action, FirstInstructionAction.announce);
    expect(decision.note, 'spoken, wrong direction');
  });

  test('a close turn needs no confirmed direction, but a usable position', () {
    final gate = FirstInstructionGate()..start(_start);
    expect(
        _evaluate(gate, consistent: false, deviation: null, nextManeuver: 30)
            .action,
        FirstInstructionAction.wait);
    final decision =
        _evaluate(gate, second: 1, deviation: null, nextManeuver: 25);
    expect(decision.action, FirstInstructionAction.announce);
    expect(decision.note, 'spoken after 1 s, close turn');
  });

  test('standing still with a consistent position speaks at once', () {
    final gate = FirstInstructionGate()..start(_start);
    final decision = _evaluate(gate, stationary: true, deviation: null);
    expect(decision.action, FirstInstructionAction.announce);
    expect(decision.note, 'spoken, standing');
  });

  test('clear forgets a pending recalculation', () {
    final gate = FirstInstructionGate()..start(_start);
    gate.clear();
    expect(gate.pending, isFalse);
    expect(
        _evaluate(gate, deviation: 90).action, FirstInstructionAction.announce);
  });

  group('travel direction against the new route', () {
    VoiceGuidance guidance(LatLng position, double? bearing) {
      final voice = VoiceGuidance()..setRoute(_route());
      voice.updateTravelDirection(position, bearing);
      return voice;
    }

    test('riding along the route fits', () {
      final position = _north(20);
      final voice = guidance(position, 2);
      expect(voice.travelDeviationFromRoute(position), closeTo(2, 1));
      expect(voice.nextManeuverDistance, closeTo(300, 1));
      expect(voice.wrongDirection, isFalse);
    });

    test('riding across the route does not fit', () {
      final position = _north(20, east: 5);
      final voice = guidance(position, 90);
      expect(voice.travelDeviationFromRoute(position), closeTo(90, 1));
      expect(
          voice.travelDeviationFromRoute(position)! >
              FirstInstructionGate.fittingDeviationDegrees,
          isTrue);
    });

    test('an unknown direction or a position far off the route is null', () {
      final position = _north(20);
      expect(
          guidance(position, null).travelDeviationFromRoute(position), isNull);
      final far = _north(20, east: 60);
      expect(guidance(far, 0).travelDeviationFromRoute(far), isNull);
    });
  });
}
