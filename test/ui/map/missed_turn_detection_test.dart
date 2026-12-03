// Leaving the route at a turn (riding straight on) gets the fast warning;
// leaving a straight section is often deliberate and keeps the slow timing.
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/ui/map/voice_guidance.dart';

const _metersPerDegree = 111320.0;

// North for 300 m, then east: a right turn at 300 m. A 'continue' maneuver
// at 150 m names the straight section and is no real turn.
CycleRoute _route() {
  const corner = LatLng(48.14 + 300 / _metersPerDegree, 11.57);
  return CycleRoute(
    const [LatLng(48.14, 11.57), corner, LatLng(48.1427, 11.576)],
    750,
    200,
    maneuvers: const [
      RouteManeuver(
          location: LatLng(48.14 + 150 / _metersPerDegree, 11.57),
          type: 'continue',
          modifier: 'straight',
          wayType: RouteWayType.road),
      RouteManeuver(
          location: corner,
          type: 'turn',
          modifier: 'right',
          roadName: 'Laimer Straße',
          wayType: RouteWayType.road),
    ],
  );
}

void _rideTo(VoiceGuidance voice, double toMeters) {
  LatLng? previous;
  for (var station = 0.0; station <= toMeters; station += 4) {
    final position = LatLng(48.14 + station / _metersPerDegree, 11.57);
    voice.updateTravelDirection(position,
        previous == null ? null : const Distance().bearing(previous, position),
        movementStart: previous);
    previous = position;
    voice.update(position, english: false, speedMetersPerSecond: 5);
  }
}

void main() {
  test('riding straight on past the right turn counts as a missed turn', () {
    final voice = VoiceGuidance()..setRoute(_route());
    _rideTo(voice, 300);
    // Continuing north: matched progress stays at the corner.
    const beyond = LatLng(48.14 + 340 / _metersPerDegree, 11.57);
    expect(voice.isOffRouteForRerouting(beyond, horizontalAccuracyMeters: 5),
        isTrue);
    expect(voice.leftRouteAtTurn(), isTrue);
  });

  test('turning off the straight section keeps the deliberate timing', () {
    final voice = VoiceGuidance()..setRoute(_route());
    _rideTo(voice, 200);
    // 200 m: 50 m past the 'continue' notice, 100 m before the real turn.
    final west = LatLng(48.14 + 200 / _metersPerDegree, 11.5695);
    expect(voice.isOffRouteForRerouting(west, horizontalAccuracyMeters: 5),
        isTrue);
    expect(voice.leftRouteAtTurn(), isFalse);
  });

  test('turning off 20 m before the turn is deliberate (field test 01.12.2026)',
      () {
    // 08:14 and 08:20: leaving 29-31 m before a turn was a missed turn.
    final early = VoiceGuidance()..setRoute(_route());
    _rideTo(early, 280);
    expect(early.leftRouteAtTurn(), isFalse);
    // Within 15 m it is still the junction itself.
    final atJunction = VoiceGuidance()..setRoute(_route());
    _rideTo(atJunction, 288);
    expect(atJunction.leftRouteAtTurn(), isTrue);
  });
}
