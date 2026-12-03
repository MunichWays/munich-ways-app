import 'package:flutter_test/flutter_test.dart';
import 'package:munich_ways/ui/map/guidance_position_trust.dart';

final _start = DateTime(2026, 11, 29, 19);

class _Rider {
  final trust = GuidancePositionTrust();
  var second = 0;
  final notes = <String>[];

  void fix(double progress,
      {double fromRoute = 2, double speed = 5, double accuracy = 10}) {
    final note = trust.observe(
      fixTime: _start.add(Duration(seconds: second++)),
      measuredProgress: progress,
      distanceFromRoute: fromRoute,
      ambiguous: false,
      speedMetersPerSecond: speed,
      horizontalAccuracyMeters: accuracy,
    );
    if (note != null) notes.add(note);
  }

  void ride(double from, double to, {double speed = 5}) {
    for (var progress = from; progress <= to; progress += speed) {
      fix(progress, speed: speed);
    }
  }
}

void main() {
  test('good fixes are trusted and learn the usual riding speed', () {
    final rider = _Rider()..ride(0, 100);
    expect(rider.trust.degraded, isFalse);
    expect(rider.trust.unreliable, isFalse);
    expect(rider.trust.stationary, isFalse);
    expect(rider.trust.estimatedProgress, isNull);
    expect(rider.trust.diagnostics, contains('usual 5.0 m/s'));
  });

  test('a standstill needs Doppler speed seen before', () {
    final silent = _Rider();
    for (var i = 0; i < 5; i++) {
      silent.fix(10, speed: 0);
    }
    // A device without speed values must never look standing.
    expect(silent.trust.stationary, isFalse);

    final rider = _Rider()..ride(0, 50);
    rider.fix(50, speed: 0.2);
    expect(rider.trust.stationary, isFalse, reason: 'one slow fix is a blip');
    rider.fix(50, speed: 0);
    expect(rider.trust.stationary, isTrue);
    expect(rider.notes.last, startsWith('standstill started'));
    rider.fix(52, speed: 2);
    expect(rider.trust.stationary, isFalse);
    expect(rider.notes.last, startsWith('standstill ended after 1 s'));
  });

  test('drift beside the route while standing is not travel', () {
    final rider = _Rider()..ride(0, 100);
    for (var i = 0; i < 20; i++) {
      rider.fix(100, fromRoute: 2.0 + i, speed: 0);
    }
    expect(rider.trust.stationary, isTrue);
    expect(rider.trust.degraded, isTrue);
    expect(rider.trust.estimatedProgress, 100);
    expect(rider.trust.unreliable, isFalse,
        reason: 'no prompt is due while standing anyway');
  });

  test('departing with a drifted fix continues at the usual speed', () {
    final rider = _Rider()..ride(0, 100);
    for (var i = 0; i < 10; i++) {
      rider.fix(100, fromRoute: 20, speed: 0);
    }
    // Android reports a slow start; the fix stays 20 m beside the route.
    rider.fix(101, fromRoute: 20, speed: 1.5);
    rider.fix(102, fromRoute: 19, speed: 4);
    rider.fix(103, fromRoute: 19, speed: 5);
    expect(rider.trust.unreliable, isTrue);
    // From the first moving match: 1.5 m/s is raised to 70% of the usual
    // 5 m/s, then 4 and 5 m/s.
    expect(rider.trust.estimatedProgress, closeTo(101 + 3.5 + 4 + 5, 0.01));
    rider.fix(140, fromRoute: 3, speed: 5);
    expect(rider.trust.degraded, isFalse);
    expect(rider.trust.estimatedProgress, isNull);
    expect(rider.notes.last,
        'position recovered after 13 s, estimate 114 m vs measured 140 m');
    expect(rider.trust.unreliable, isTrue, reason: 'held a few seconds');
    rider.ride(145, 180);
    expect(rider.trust.unreliable, isFalse);
  });

  test('a frozen match while moving degrades after two fixes', () {
    final rider = _Rider()..ride(0, 100);
    rider.fix(100, speed: 5);
    expect(rider.trust.degraded, isFalse);
    rider.fix(100, speed: 5);
    expect(rider.trust.degraded, isTrue);
    expect(rider.notes.last, startsWith('position degraded: progress frozen'));
    expect(rider.trust.estimatedProgress, 105);
  });

  test('dead reckoning is limited in distance and time', () {
    final rider = _Rider()..ride(0, 100);
    for (var i = 0; i < 40; i++) {
      rider.fix(100, fromRoute: 18, speed: 6);
    }
    expect(rider.trust.estimatedProgress,
        100 + GuidancePositionTrust.maximumEstimateAheadMeters);
  });

  test('accuracy clearly worse than usual is briefly unreliable', () {
    // 14:15, underpass: 5-7 m before, then 11-14 m while the fix lagged
    // ~30 m, at a reported 1-2 m/s with a slowly advancing match.
    final rider = _Rider();
    for (var progress = 0.0; progress <= 100; progress += 5) {
      rider.fix(progress, accuracy: 6);
    }
    rider.fix(102, speed: 1.5, accuracy: 9);
    expect(rider.trust.unreliable, isFalse, reason: 'within usual + 4 m');
    rider.fix(104, speed: 1.5, accuracy: 11);
    expect(rider.trust.unreliable, isTrue);
    expect(rider.trust.degraded, isFalse, reason: 'no dead reckoning');
    rider.fix(110, accuracy: 13);
    rider.fix(115, accuracy: 7);
    expect(rider.trust.unreliable, isTrue, reason: 'held 2 s');
    rider.fix(120, accuracy: 6);
    rider.fix(125, accuracy: 6);
    expect(rider.trust.unreliable, isFalse,
        reason: 'the correct prompt after the underpass remains');
  });

  test('worse accuracy at the usual speed keeps distance prompts', () {
    // Street canyon without lag: the advance notice must remain.
    final rider = _Rider();
    for (var progress = 0.0; progress <= 100; progress += 5) {
      rider.fix(progress, accuracy: 6);
    }
    rider.fix(105, accuracy: 13);
    rider.fix(110, accuracy: 14);
    expect(rider.trust.unreliable, isFalse);
    expect(rider.trust.positionConsistent, isFalse,
        reason: 'no recalculation from it, though');
  });

  test('a jump beyond the measured speed is inconsistent until 3 good fixes',
      () {
    final rider = _Rider()..ride(0, 100);
    expect(rider.trust.positionConsistent, isTrue);
    // 14:00:54 under the bridge: 7.8 m in 1 s at 3.5 m/s.
    rider.trust.observe(
        fixTime: _start.add(Duration(seconds: rider.second++)),
        measuredProgress: 103,
        distanceFromRoute: 30,
        speedMetersPerSecond: 3.5,
        horizontalAccuracyMeters: 8,
        movedMeters: 7.8);
    expect(rider.trust.positionConsistent, isFalse);
    for (var i = 0; i < 2; i++) {
      rider.trust.observe(
          fixTime: _start.add(Duration(seconds: rider.second++)),
          measuredProgress: 106,
          distanceFromRoute: 30,
          speedMetersPerSecond: 3.5,
          horizontalAccuracyMeters: 8,
          movedMeters: 3.6);
      expect(rider.trust.positionConsistent, isFalse);
    }
    final note = rider.trust.observe(
        fixTime: _start.add(Duration(seconds: rider.second++)),
        measuredProgress: 109,
        distanceFromRoute: 30,
        speedMetersPerSecond: 3.5,
        horizontalAccuracyMeters: 8,
        movedMeters: 3.4);
    expect(rider.trust.positionConsistent, isTrue);
    expect(note, 'position consistent again after 3 s');
  });

  test('normal riding and turning corners stay consistent', () {
    final rider = _Rider();
    for (var i = 0; i < 20; i++) {
      rider.trust.observe(
          fixTime: _start.add(Duration(seconds: i)),
          measuredProgress: i * 5.0,
          distanceFromRoute: 3,
          speedMetersPerSecond: 5,
          horizontalAccuracyMeters: 6,
          // A chord through a corner is shorter; noise adds a few metres.
          movedMeters: i.isEven ? 3.5 : 7.5);
    }
    expect(rider.trust.positionConsistent, isTrue);
  });

  test('a generally poor accuracy does not become suspect', () {
    final rider = _Rider();
    for (var progress = 0.0; progress <= 100; progress += 5) {
      rider.fix(progress, accuracy: 12);
    }
    rider.fix(105, accuracy: 14);
    expect(rider.trust.unreliable, isFalse);
  });

  test('a re-anchor behind the last match restarts the estimate', () {
    final rider = _Rider()..ride(0, 100);
    rider.fix(100, fromRoute: 18);
    rider.fix(100, fromRoute: 18);
    expect(rider.trust.estimatedProgress, greaterThan(100));
    rider.fix(60, fromRoute: 3);
    expect(rider.trust.degraded, isFalse);
    expect(rider.trust.estimatedProgress, isNull);
  });

  test('without a route match only the standstill is tracked', () {
    final rider = _Rider()..ride(0, 100);
    rider.fix(100, fromRoute: 18);
    rider.trust.observe(
        fixTime: _start.add(Duration(seconds: rider.second++)),
        measuredProgress: null,
        speedMetersPerSecond: 0,
        horizontalAccuracyMeters: 10);
    rider.trust.observe(
        fixTime: _start.add(Duration(seconds: rider.second++)),
        measuredProgress: null,
        speedMetersPerSecond: 0,
        horizontalAccuracyMeters: 10);
    expect(rider.trust.stationary, isTrue);
    expect(rider.trust.degraded, isFalse);
    expect(rider.trust.unreliable, isFalse);
  });

  test('reset keeps the riding speed, clear forgets it', () {
    final rider = _Rider()..ride(0, 100);
    rider.trust.reset();
    expect(rider.trust.active, isFalse);
    expect(rider.trust.diagnostics, 'trust inactive');
    rider.fix(0, speed: 0);
    rider.fix(0, speed: 0);
    expect(rider.trust.stationary, isTrue, reason: 'speed seen before reset');
    rider.trust.clear();
    rider.fix(0, speed: 0);
    rider.fix(0, speed: 0);
    expect(rider.trust.stationary, isFalse);
  });

  test('an offset fix progressing at riding speed keeps distance prompts', () {
    // Field test 01.12.2026, screen off: fixes 12-23 m beside the route for
    // up to 40 s progressed at riding speed; every approach was suppressed.
    final rider = _Rider()..ride(0, 100);
    for (var progress = 105.0; progress <= 160; progress += 5) {
      rider.fix(progress, fromRoute: 18);
    }
    expect(rider.trust.degraded, isTrue);
    expect(rider.trust.unreliable, isFalse);
    // Lagging beside the route: 1 m per second at 5 m/s.
    for (var progress = 161.0; progress <= 165; progress += 1) {
      rider.fix(progress, fromRoute: 18);
    }
    expect(rider.trust.unreliable, isTrue);
  });
}
