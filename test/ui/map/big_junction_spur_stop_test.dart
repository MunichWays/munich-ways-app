// Real RadlNavi response (catalog v26, 28.11.2026) over public streets: the
// intermediate stop at Marsstraße/Pappenheimstraße lies at the end of a hook,
// so the route uses the same carriageway three times and then crosses the
// big junction. Reproduces a field test where the stop was accepted early,
// the junction was matched on the wrong pass and guidance stalled.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/api/radlnavi_api.dart';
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

double _length(List<LatLng> points) {
  final mx = 111320 * cos(points.first.latitude * pi / 180);
  var total = 0.0;
  for (var i = 0; i < points.length - 1; i++) {
    final dx = (points[i + 1].longitude - points[i].longitude) * mx,
        dy = (points[i + 1].latitude - points[i].latitude) * 111320;
    total += sqrt(dx * dx + dy * dy);
  }
  return total;
}

void main() {
  test('hooked intermediate stop keeps progress and the big junction pass', () {
    final data = jsonDecode(File('test/fixtures/big_junction_spur_stop.json')
        .readAsStringSync()) as Map<String, dynamic>;
    final waypoints = (data['waypoints'] as List)
        .map((w) => LatLng((w['location'][1] as num).toDouble(),
            (w['location'][0] as num).toDouble()))
        .toList();
    final route = RadlNaviApi().parseResponse(data, waypoints);
    expect(route.bigJunctions, hasLength(1));
    final stopDistance =
        (data['routes'][0]['legs'][0]['distance'] as num).toDouble();

    final voice = VoiceGuidance()
      ..setRoute(route,
          initialPosition: route.points.first,
          intermediateDestinationNames: const [null]);
    final spoken = <double, String>{};
    var time = DateTime.utc(2026, 11, 28);
    var enteredJunction = false;
    LatLng? previous;
    final total = _length(route.points);
    for (var station = 0.0; station <= total + 1; station += 4) {
      final position = _at(route.points, station);
      time = time.add(const Duration(seconds: 1));
      voice.updateBigJunctionPosition(position,
          fixTime: time, horizontalAccuracyMeters: 5);
      voice.updateTravelDirection(
          position,
          previous == null ||
                  const Distance().as(LengthUnit.Meter, previous, position) < 1
              ? null
              : const Distance().bearing(previous, position),
          movementStart: previous);
      previous = position;
      enteredJunction |= voice.inBigJunction;
      voice.display(position, english: false, speedMetersPerSecond: 4);
      final text =
          voice.update(position, english: false, speedMetersPerSecond: 4);
      if (text != null) spoken[station] = text;
      expect(voice.isOffRouteForRerouting(position), isFalse,
          reason: 'at $station m');
    }

    final arrival = spoken.entries
        .where((e) => e.value == 'Du hast das Zwischenziel 1 erreicht.')
        .toList();
    expect(arrival, hasLength(1));
    // Not where the first pass comes within 25 m of the stop but is still
    // far from it along the route.
    expect(arrival.single.key, greaterThanOrEqualTo(stopDistance - 25 - 4));
    // Marsplatz follows 14 m after the exit (big_junction_close_exit_turn).
    expect(
        spoken.values,
        containsAllInOrder([
          'An der großen Kreuzung geradeaus fahren, danach sofort rechts.',
          'Hier rechts abbiegen, auf Marsplatz.',
        ]));
    expect(spoken.values.where((t) => t.startsWith('Keine Ansage')), isEmpty);
    expect(enteredJunction, isTrue);
    expect(voice.inBigJunction, isFalse);
    expect(spoken.values.last, 'Du hast das Ziel erreicht.');
  });
}
