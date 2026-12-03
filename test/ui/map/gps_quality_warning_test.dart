import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/ui/map/gps_quality_warning.dart';
import 'package:munich_ways/ui/map/voice_guidance.dart';

// Field test 02.12.2026: knowing that prompts may come late, the rider can
// watch for the turn. Warn after a lasting poor episode, at most every 5 min.
final _start = DateTime(2026, 12, 2, 18);

void main() {
  bool fix(GpsQualityWarning warning, int second,
          {bool poor = true, bool riding = true, bool offRoute = false}) =>
      warning.update(
          now: _start.add(Duration(seconds: second)),
          poor: poor,
          riding: riding,
          offRoute: offRoute);

  test('warns once after 20 s of poor position while riding', () {
    final warning = GpsQualityWarning();
    for (var second = 0; second < 20; second++) {
      expect(fix(warning, second), isFalse);
    }
    expect(fix(warning, 20), isTrue);
    for (var second = 21; second < 120; second++) {
      expect(fix(warning, second), isFalse, reason: 'once per episode');
    }
  });

  test('a short poor episode is no reason to warn', () {
    final warning = GpsQualityWarning();
    for (var second = 0; second < 60; second++) {
      expect(fix(warning, second, poor: second % 15 != 0), isFalse);
    }
  });

  test('at most one warning per 5 minutes', () {
    final warning = GpsQualityWarning();
    expect(fix(warning, 0), isFalse);
    expect(fix(warning, 20), isTrue);
    fix(warning, 30, poor: false);
    expect(fix(warning, 40), isFalse);
    expect(fix(warning, 60), isFalse, reason: 'within the pause');
    fix(warning, 200, poor: false);
    expect(fix(warning, 320), isFalse);
    expect(fix(warning, 340), isTrue, reason: '5 minutes after the last one');
  });

  test('leaving the route and standing do not warn', () {
    final warning = GpsQualityWarning();
    for (var second = 0; second <= 60; second++) {
      expect(fix(warning, second, offRoute: true), isFalse);
    }
    for (var second = 61; second <= 120; second++) {
      expect(fix(warning, second, riding: false), isFalse);
    }
    // Standing paused the episode; riding on, the poor position counts.
    expect(fix(warning, 121), isTrue);
  });

  test('reset forgets the previous ride', () {
    final warning = GpsQualityWarning();
    fix(warning, 0);
    expect(fix(warning, 20), isTrue);
    warning.reset();
    fix(warning, 30);
    expect(fix(warning, 50), isTrue);
  });

  test('texts', () {
    expect(GpsQualityWarning.message(english: false),
        'GPS-Position ungenau. Ansagen können verspätet kommen.');
    expect(GpsQualityWarning.message(english: true),
        'GPS position imprecise. Directions may come late.');
  });

  group('position quality from the observed fixes', () {
    const metersPerDegree = 111320.0;
    LatLng at(double north, {double east = 0}) => LatLng(
        48.14 + north / metersPerDegree,
        11.57 + east / (metersPerDegree * 0.667));
    VoiceGuidance guidance() => VoiceGuidance()
      ..setRoute(CycleRoute([at(0), at(500)], 500, 120,
          maneuvers: [
            RouteManeuver(location: at(400), type: 'turn', modifier: 'right'),
          ]));

    void ride(VoiceGuidance voice, double from, double to,
        {double east = 0, required DateTime Function() time}) {
      for (var station = from; station <= to; station += 5) {
        voice.observeFix(at(station, east: east),
            fixTime: time(),
            speedMetersPerSecond: 5,
            horizontalAccuracyMeters: 5);
        // As in the app: the guidance pass advances the matched progress.
        voice.update(at(station, east: east),
            english: false, speedMetersPerSecond: 5);
      }
    }

    test('fixes on the route are not poor, 18 m beside are', () {
      final voice = guidance();
      var second = 0;
      DateTime time() => _start.add(Duration(seconds: second++));
      expect(voice.positionPoor, isFalse, reason: 'inactive before a fix');
      ride(voice, 0, 100, time: time);
      expect(voice.positionPoor, isFalse);
      // Progressing at riding speed, yet 18 m beside the route: prompts
      // may come late although the movement looks plausible.
      ride(voice, 105, 150, east: 18, time: time);
      expect(voice.positionPoor, isTrue);
      ride(voice, 155, 200, time: time);
      expect(voice.positionPoor, isFalse);
    });
  });
}
