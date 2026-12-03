// Coordinate-free diagnostics for road-test logs: the route summary must show
// extra turns and the start offset; per-fix lines appear only near a turn.
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/ui/map/voice_guidance.dart';

CycleRoute _route() => CycleRoute(
      const [LatLng(48.14, 11.57), LatLng(48.15, 11.57)],
      1112,
      300,
      maneuvers: const [
        RouteManeuver(
            location: LatLng(48.141, 11.57),
            type: 'turn',
            modifier: 'right',
            roadName: 'Laimer Straße',
            wayType: RouteWayType.road),
      ],
    );

void main() {
  test('route summary lists maneuvers with names and the start offset', () {
    final voice = VoiceGuidance()..setRoute(_route());
    final summary = voice.routeDiagnostics(const LatLng(48.14, 11.5701));
    expect(summary, contains('start 7.4 m away'));
    expect(summary, contains('7.4 m from route at 0 m'));
    expect(summary, contains('turn/right at 111 m "Laimer Straße"'));
    expect(summary, isNot(contains('11.57')));
  });

  test('per-fix diagnostics appear only within 80 m of the next turn', () {
    final voice = VoiceGuidance()..setRoute(_route());
    expect(voice.approachDiagnostics(), isNull);
    final lines = <double, String?>{};
    LatLng? previous;
    for (var station = 0.0; station <= 60; station += 4) {
      final position = LatLng(48.14 + station / 111320, 11.57);
      voice.updateTravelDirection(
          position,
          previous == null
              ? null
              : const Distance().bearing(previous, position),
          movementStart: previous);
      previous = position;
      voice.update(position, english: false, speedMetersPerSecond: 4);
      lines[station] = voice.approachDiagnostics();
    }
    expect(lines[24], isNull, reason: '87 m before the turn');
    expect(lines[32], contains('measured 32 m'));
    expect(lines[32], contains('next turn/right at 111 m'));
    expect(lines[60], contains('predicted 72 m'));
    expect(lines[60], contains('from route 0.0 m'));
    expect(lines.values.whereType<String>().join(), isNot(contains('48.')));
  });
}
