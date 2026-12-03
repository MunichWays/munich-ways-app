import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/ui/map/voice_guidance.dart';

// Field test 01.12.2026: exact metres cannot be judged on a bike, and GPS
// can be off by tens of metres. Spoken distances use easy values.
void main() {
  test('German distances are rounded to easy values', () {
    String spoken(int meters) =>
        VoiceGuidance.spokenDistance(meters, english: false);
    expect(spoken(10), 'Gleich');
    expect(spoken(60), 'Gleich');
    expect(spoken(99), 'Gleich');
    expect(spoken(120), 'In 100 Metern');
    expect(spoken(130), 'In 150 Metern');
    expect(spoken(290), 'In 300 Metern');
    expect(spoken(740), 'In 700 Metern');
    expect(spoken(960), 'In einem Kilometer');
    expect(spoken(1240), 'In einem Kilometer');
    expect(spoken(1400), 'In anderthalb Kilometern');
    expect(spoken(2000), 'In 2 Kilometern');
    expect(spoken(2600), 'In zweieinhalb Kilometern');
    expect(spoken(4700), 'In viereinhalb Kilometern');
    expect(spoken(7300), 'In 7 Kilometern');
  });

  test('English distances use the same steps', () {
    String spoken(int meters) =>
        VoiceGuidance.spokenDistance(meters, english: true);
    expect(spoken(50), 'Shortly');
    expect(spoken(130), 'In 150 meters');
    expect(spoken(1000), 'In one kilometer');
    expect(spoken(1500), 'In one and a half kilometers');
    expect(spoken(2500), 'In 2.5 kilometers');
    expect(spoken(6000), 'In 6 kilometers');
  });

  test('the approach names no distance', () {
    const turn = RouteManeuver(
        location: LatLng(48.14, 11.57), type: 'turn', modifier: 'right');
    expect(
        VoiceGuidance.formatManeuver(turn, english: false, distanceMeters: 50),
        'Gleich rechts abbiegen.');
    expect(
        VoiceGuidance.formatManeuver(turn, english: true, distanceMeters: 50),
        'Shortly, turn right.');
    expect(
        VoiceGuidance.formatManeuver(turn, english: false, distanceMeters: 400),
        'In 400 Metern rechts abbiegen.');
  });
}
