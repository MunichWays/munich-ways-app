import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/model/big_junction.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/ui/map/voice_guidance.dart';

const _start = LatLng(48.1400, 11.5700);
LatLng _north(double meters) => const Distance().offset(_start, meters, 0);
LatLng _east(LatLng point, double meters) =>
    const Distance().offset(point, meters, 90);

/// Out and back over the same street with an intermediate stop at the far
/// end. RadlNavi reports one big junction occurrence per direction.
CycleRoute _outAndBack() {
  final a = _north(170), b = _north(260), stop = _north(400);
  final destination = _east(_start, 50);
  final south = _north(195), north = _north(235);
  final polygon = [
    _east(south, -15),
    _east(south, 15),
    _east(north, 15),
    _east(north, -15),
    _east(south, -15),
  ];
  RouteBigJunction junction(String id, LatLng entry, LatLng exit,
          double entryDistance, LatLng outgoing) =>
      RouteBigJunction(
          occurrenceId: id,
          movement: 'straight',
          entry: entry,
          exit: exit,
          polygon: polygon,
          entryDistance: entryDistance,
          exitDistance: entryDistance + 40,
          outgoing: outgoing);
  return CycleRoute(
    [_start, a, b, stop, b, a, _start, destination],
    850,
    200,
    maneuvers: [
      RouteManeuver(location: stop, type: 'arrive'),
      RouteManeuver(location: destination, type: 'arrive'),
    ],
    bigJunctions: [
      junction('outbound', south, north, 195, b),
      junction('return', north, south, 565, a),
    ],
  );
}

LatLng _along(List<LatLng> points, double distance) {
  for (var i = 0; i < points.length - 1; i++) {
    final length =
        const Distance().as(LengthUnit.Meter, points[i], points[i + 1]);
    if (distance <= length) {
      final t = length == 0 ? 0.0 : distance / length;
      return LatLng(
          points[i].latitude +
              (points[i + 1].latitude - points[i].latitude) * t,
          points[i].longitude +
              (points[i + 1].longitude - points[i].longitude) * t);
    }
    distance -= length;
  }
  return points.last;
}

enum _Heading { travelled, unavailable, reversed }

({List<String> spoken, List<String?> displays}) _ride(_Heading heading) {
  final route = _outAndBack();
  final voice = VoiceGuidance()
    ..setRoute(route,
        initialPosition: _start, intermediateDestinationNames: const [null]);
  final spoken = <String>[];
  final displays = <String?>[];
  var time = DateTime.utc(2026, 11, 28);
  LatLng? previous;
  for (var station = 0.0; station <= 850; station += 4) {
    final position = _along(route.points, station);
    time = time.add(const Duration(seconds: 1));
    voice.updateBigJunctionPosition(position,
        fixTime: time, horizontalAccuracyMeters: 5);
    final moved = previous != null &&
        const Distance().as(LengthUnit.Meter, previous, position) >= 1;
    final bearing = moved ? const Distance().bearing(previous, position) : null;
    voice.updateTravelDirection(
        position,
        switch (heading) {
          _Heading.travelled => bearing,
          _Heading.unavailable => null,
          _Heading.reversed => bearing == null ? null : (bearing + 180) % 360,
        },
        movementStart: previous);
    previous = position;
    displays.add(voice.display(position, english: false)?.text);
    final text = voice.update(position, english: false);
    if (text != null) spoken.add(text);
  }
  return (spoken: spoken, displays: displays);
}

void main() {
  const prompt = 'An der großen Kreuzung geradeaus fahren.';
  const overlap = 'Hin- und Rückweg sind hier gleich. Auf Karte achten.';

  test('announces both directions of a big junction on an overlap', () {
    final ride = _ride(_Heading.travelled);
    expect(ride.spoken.first, overlap);
    // 120 m and 40 m prompts on the outbound and on the return pass.
    expect(ride.spoken.where((text) => text == prompt), hasLength(4),
        reason: ride.spoken.join(' | '));
    expect(ride.spoken, contains('Du hast das Zwischenziel 1 erreicht.'));
    expect(ride.spoken.last, 'Du hast das Ziel erreicht.');
    expect(
        ride.displays.where((text) =>
            text != null && RegExp(r'^\d+ m große Kreuzung').hasMatch(text)),
        isNotEmpty);
  });

  for (final heading in [_Heading.unavailable, _Heading.reversed]) {
    test('keeps an overlap map-only without a matching heading ($heading)', () {
      final ride = _ride(heading);
      expect(ride.spoken.first, overlap);
      expect(ride.spoken, isNot(contains(prompt)));
      expect(
          ride.displays.where((text) =>
              text?.contains('große Kreuzung') == true &&
              RegExp(r'^\d+ m').hasMatch(text!)),
          isEmpty);
    });
  }
}
