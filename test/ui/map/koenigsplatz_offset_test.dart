// Real RadlNavi response (29.11.2026) over public streets: Königsplatz west,
// left at the end of the road, then the cycle crossing to Brienner Straße
// with a slight left / slight right jog 18 m apart.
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
          File('test/fixtures/koenigsplatz_offset.json').readAsStringSync())
      as Map<String, dynamic>;
  final waypoints = (data['waypoints'] as List)
      .map((w) => LatLng((w['location'][1] as num).toDouble(),
          (w['location'][0] as num).toDouble()))
      .toList();
  return RadlNaviApi().parseResponse(data, waypoints);
}

void main() {
  test('Königsplatz jog is announced as both turns while riding through', () {
    final route = _route();
    final voice = VoiceGuidance()..setRoute(route);
    final spoken = <double, String>{};
    final displays = <double, String>{};
    var time = DateTime.utc(2026, 11, 29);
    LatLng? previous;
    for (var station = 0.0; station <= 284; station += 4) {
      final position = _at(route.points, station);
      time = time.add(const Duration(seconds: 1));
      voice.updateTravelDirection(
          position,
          previous == null
              ? null
              : const Distance().bearing(previous, position),
          movementStart: previous);
      previous = position;
      final display =
          voice.display(position, english: false, speedMetersPerSecond: 4);
      if (display != null) displays[station] = display.text;
      final text =
          voice.update(position, english: false, speedMetersPerSecond: 4);
      if (text != null) spoken[station] = text;
    }
    expect(
        spoken.values,
        containsAllInOrder([
          'Hier links abbiegen.',
          'In 50 Metern leicht links, danach sofort leicht rechts.',
          'Hier leicht links, danach sofort leicht rechts.',
          'Hier leicht rechts halten.',
          'Du hast das Ziel erreicht.',
        ]),
        reason: '$spoken');
    // The jog (18 m) must not be filtered as a kerb-level offset.
    expect(
        displays[220], 'Hier leicht links halten, danach sofort leicht rechts');
  });
}
