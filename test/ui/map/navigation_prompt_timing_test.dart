import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/ui/map/voice_guidance.dart';

// Exact projection distances, independent of live routing and inferred corners.
LatLng _at(double meters) => LatLng(48.14 + meters / 111320, 11.57);

RouteManeuver _turn(double meters, String modifier,
        {String name = 'Erste Straße', RouteWayType? enteringWayType}) =>
    RouteManeuver(
        location: _at(meters),
        type: 'turn',
        modifier: modifier,
        roadName: name,
        wayType: RouteWayType.road,
        enteringWayType: enteringWayType);

CycleRoute _route(List<RouteManeuver> maneuvers) =>
    CycleRoute([_at(0), _at(800)], 800, 240, maneuvers: maneuvers);

void main() {
  for (final english in [false, true]) {
    test('late automatic approach waits for the immediate turn ($english)', () {
      final guidance = VoiceGuidance()..setRoute(_route([_turn(100, 'right')]));
      // Below 25 m the approach is skipped; the immediate prompt follows.
      expect(guidance.update(_at(76), english: english), isNull);
      expect(
          guidance.announceCurrentManeuver(_at(77), english: english), isNull);
      expect(guidance.update(_at(80), english: english), isNull);
      expect(guidance.display(_at(80), english: english)?.text,
          'In 20 m ${english ? 'right' : 'rechts'}');
      expect(
          guidance.update(_at(88), english: english),
          english
              ? 'Turn right, onto Erste Straße here.'
              : 'Hier rechts abbiegen, in Erste Straße.');
      expect(guidance.update(_at(90), english: english), isNull);
    });

    test(
        '40 metres still permits one approach and one immediate turn ($english)',
        () {
      final guidance = VoiceGuidance()..setRoute(_route([_turn(100, 'right')]));
      expect(
          guidance.update(_at(60), english: english),
          english
              ? 'Shortly, turn right, onto Erste Straße.'
              : 'Gleich rechts abbiegen, in Erste Straße.');
      expect(guidance.update(_at(70), english: english), isNull);
      expect(guidance.update(_at(88), english: english),
          contains(english ? 'here' : 'Hier'));
    });

    test('explicit speaker repeat stays useful with little lead ($english)',
        () {
      final guidance = VoiceGuidance()..setRoute(_route([_turn(100, 'right')]));
      expect(
          guidance.announceCurrentManeuver(_at(78),
              english: english, repeat: true),
          english ? 'Shortly, turn right.' : 'Gleich rechts.');
      expect(guidance.update(_at(80), english: english), isNull);
      expect(guidance.update(_at(88), english: english),
          contains(english ? 'here' : 'Hier'));
    });

    test('speed lookahead also suppresses a late approach ($english)', () {
      final guidance = VoiceGuidance()..setRoute(_route([_turn(100, 'right')]));
      const speed = 30 / 3.6;
      expect(
          guidance.update(_at(52),
              english: english, speedMetersPerSecond: speed),
          isNull);
      expect(
          guidance.update(_at(65),
              english: english, speedMetersPerSecond: speed),
          contains(english ? 'here' : 'Hier'));
    });

    test('close pair is short; the second turn can name its road ($english)',
        () {
      final guidance = VoiceGuidance()
        ..setRoute(_route([
          _turn(100, 'right'),
          _turn(122, 'left', name: 'Schloßschmidstraße'),
        ]));
      expect(
          guidance.update(_at(41), english: english),
          english
              ? 'Shortly, turn right, then immediately turn left.'
              : 'Gleich rechts, danach sofort links.');
      expect(
          guidance.update(_at(90), english: english),
          english
              ? 'Turn right here, then immediately turn left.'
              : 'Hier rechts, danach sofort links.');
      expect(
          guidance.update(_at(126), english: english),
          english
              ? 'Turn left, onto Schloßschmidstraße here.'
              : 'Hier links abbiegen, in Schloßschmidstraße.');
      expect(guidance.update(_at(130), english: english), isNull);
    });
  }

  test('third close turn keeps the middle instruction short too', () {
    final guidance = VoiceGuidance()
      ..setRoute(_route([
        _turn(100, 'right'),
        _turn(122, 'left', name: 'Zweite Straße'),
        _turn(148, 'sharp right', name: 'Dritte Straße'),
      ]));
    expect(guidance.update(_at(90), english: false),
        'Hier rechts, danach sofort links.');
    expect(guidance.update(_at(126), english: false),
        'Hier links, danach sofort scharf rechts.');
    expect(guidance.update(_at(151), english: false),
        'Hier scharf rechts abbiegen, in Dritte Straße.');
  });

  test('compact pair retains slight/sharp directions and way changes', () {
    final guidance = VoiceGuidance()
      ..setRoute(_route([
        _turn(100, 'sharp right', enteringWayType: RouteWayType.cycleway),
        _turn(122, 'slight left', enteringWayType: RouteWayType.road),
      ]));
    expect(guidance.update(_at(90), english: false),
        'Hier scharf rechts, auf Radweg, danach sofort leicht links, auf Straße.');
  });

  test('compact roundabout keeps its exit number', () {
    final guidance = VoiceGuidance()
      ..setRoute(_route([
        RouteManeuver(location: _at(100), type: 'roundabout', exit: 3),
        _turn(122, 'right'),
      ]));
    expect(guidance.update(_at(90), english: false),
        'Hier im Kreisverkehr die dritte Ausfahrt nehmen, danach sofort rechts.');
  });

  for (final english in [false, true]) {
    test('roundabout exit is never announced as straight on ($english)', () {
      // Karolinenplatz: RadlNavi reports the exit node as "exit rotary" with
      // modifier "straight", the bearing change when leaving the circle.
      final guidance = VoiceGuidance()
        ..setRoute(_route([
          RouteManeuver(
              location: _at(100),
              type: 'rotary',
              modifier: 'right',
              exit: 3,
              roadName: 'Brienner Straße'),
          RouteManeuver(
              location: _at(229),
              type: 'exit rotary',
              modifier: 'straight',
              exit: 3,
              roadName: 'Brienner Straße',
              wayType: RouteWayType.road),
        ]));
      expect(
          guidance.update(_at(90), english: english),
          english
              ? 'Take exit 3 at the roundabout here.'
              : 'Hier im Kreisverkehr die dritte Ausfahrt nehmen.');
      // Ride through the circle within the progress matching window.
      expect(guidance.update(_at(160), english: english), isNull);
      expect(guidance.display(_at(220), english: english)?.text,
          english ? 'Exit right here' : 'Hier rechts ausfahren');
      expect(
          guidance.update(_at(220), english: english),
          english
              ? 'Exit right, onto Brienner Straße here.'
              : 'Hier rechts ausfahren, in Brienner Straße.');
    });
  }

  test('replaced route recovers after a suppressed late approach', () {
    final guidance = VoiceGuidance()..setRoute(_route([_turn(100, 'right')]));
    expect(guidance.update(_at(78), english: false), isNull);
    guidance.setRoute(_route([_turn(200, 'left', name: 'Neue Straße')]));
    expect(guidance.resumeAt(_at(78)), isTrue);
    expect(guidance.announceCurrentManeuver(_at(78), english: false),
        'In 100 Metern links abbiegen, in Neue Straße.');
    expect(guidance.update(_at(78), english: false), isNull);
  });

  for (final speed in [0.0, -1.0, double.nan, double.infinity]) {
    test('unusable speed retains distance based guidance ($speed)', () {
      final guidance = VoiceGuidance()..setRoute(_route([_turn(100, 'right')]));
      expect(
          guidance.update(_at(78), english: false, speedMetersPerSecond: speed),
          isNull);
      expect(
          guidance.update(_at(90), english: false, speedMetersPerSecond: speed),
          'Hier rechts abbiegen, in Erste Straße.');
    });
  }
}
