import 'package:flutter_test/flutter_test.dart';
import 'package:munich_ways/ui/map/gps_quality_warning.dart';

// Field test 02.12.2026: knowing that prompts may come late, the rider can
// watch for the turn. Field test 03.12.2026 (#316): only the GPS signal
// decides, never the distance from the route, and the screen off is never
// judged more tolerantly than the screen on.
final _start = DateTime(2026, 12, 3, 13);

/// One fix per second.
class _Ride {
  _Ride([GpsQualityWarning? warning])
      : warning = warning ?? GpsQualityWarning();

  final GpsQualityWarning warning;
  int second = 0;

  bool fix({
    double accuracy = 4,
    double speed = 5,
    double? moved,
    bool screenOn = true,
    bool riding = true,
    bool offRoute = false,
  }) =>
      warning.update(
        now: _start.add(Duration(seconds: second++)),
        horizontalAccuracyMeters: accuracy,
        speedMetersPerSecond: speed,
        movedMeters: moved ?? speed,
        screenOn: screenOn,
        riding: riding,
        offRoute: offRoute,
      );

  /// [seconds] fixes; returns the seconds at which a warning came.
  List<int> ride(
    int seconds, {
    double accuracy = 4,
    double speed = 5,
    double? moved,
    bool screenOn = true,
    bool riding = true,
    bool offRoute = false,
  }) {
    final warnings = <int>[];
    for (var i = 0; i < seconds; i++) {
      final at = second;
      if (fix(
          accuracy: accuracy,
          speed: speed,
          moved: moved,
          screenOn: screenOn,
          riding: riding,
          offRoute: offRoute)) {
        warnings.add(at);
      }
    }
    return warnings;
  }
}

void main() {
  test('warns once after 20 s of a poor signal while riding', () {
    final ride = _Ride();
    expect(ride.ride(30), isEmpty);
    expect(ride.ride(120, accuracy: 15), [50]);
  });

  test('a short poor episode is no reason to warn', () {
    final ride = _Ride();
    expect(ride.ride(30), isEmpty);
    for (var i = 0; i < 6; i++) {
      expect(ride.ride(12, accuracy: 15), isEmpty);
      // Three good fixes end the episode.
      expect(ride.ride(3), isEmpty);
    }
  });

  test('a jump that the measured speed cannot explain is a poor signal', () {
    final ride = _Ride();
    ride.ride(30);
    ride.fix(moved: 15);
    expect(ride.warning.poorReason, 'moved 15.0 m at 5.0 m/s');
    expect(ride.ride(2), isEmpty);
    expect(ride.warning.signalPoor, isTrue, reason: 'two good fixes');
    ride.fix();
    expect(ride.warning.signalPoor, isFalse);
  });

  test('accuracy above 20 m is poor whatever the reference', () {
    final ride = _Ride();
    expect(ride.ride(30, accuracy: 12), isEmpty);
    expect(ride.ride(30, accuracy: 25), [50]);
  });

  test(
      'riding beside the route or on an own way back to a new route '
      'is no poor signal (#316, Donnersbergerbruecke)', () {
    final ride = _Ride();
    // Screen on, usual accuracy 7 m on this ride.
    expect(ride.ride(60, accuracy: 7), isEmpty);
    // Log 03.12.2026, 13:12:51-13:13:22, after a missed turn under the
    // bridge: 26-166 m from the recalculated route, the old rule warned at
    // 13:13:07. (accuracy m, Doppler m/s, moved m); 13:12:53 and
    // 13:13:15-21 were not logged and use neighbouring values.
    const fixes = [
      (14.0, 3.9, 8.8),
      (13.0, 2.9, 7.7),
      (12.0, 2.3, 7.0),
      (11.0, 4.8, 8.1),
      (10.0, 2.8, 6.6),
      (9.0, 4.2, 6.3),
      (7.0, 3.7, 5.7),
      (7.0, 4.7, 6.7),
      (7.0, 4.2, 6.5),
      (8.0, 4.9, 6.5),
      (9.0, 5.2, 9.5),
      (10.0, 5.9, 6.8),
      (10.0, 4.9, 4.8),
      (10.0, 5.3, 11.6),
      (10.0, 4.6, 5.7),
      (9.0, 5.5, 6.8),
      (8.0, 4.6, 3.0),
      (8.0, 5.0, 5.7),
      (7.0, 4.8, 4.6),
      (7.0, 4.5, 4.3),
      (6.0, 4.5, 3.8),
      (6.0, 5.2, 5.6),
      (6.0, 4.9, 4.7),
      (5.0, 4.9, 4.7),
      (5.0, 5.0, 5.0),
      (5.0, 5.0, 5.0),
      (4.0, 5.0, 5.0),
      (4.0, 5.0, 5.0),
      (4.0, 5.0, 5.0),
      (4.0, 5.0, 5.0),
      (4.0, 5.0, 5.0),
      (4.0, 5.2, 5.5),
    ];
    for (final (accuracy, speed, moved) in fixes) {
      expect(ride.fix(accuracy: accuracy, speed: speed, moved: moved), isFalse,
          reason: 'second ${ride.second - 1}');
    }
    expect(ride.warning.signalPoor, isFalse);
  });

  group('screen off', () {
    test('without a screen-on fix, 10-13 m are compared with 5 m', () {
      // Field test 03.12.2026: a ride started with the screen off learnt
      // 11 m as usual and never warned.
      final ride = _Ride();
      expect(ride.ride(60, accuracy: 11, screenOn: false), [20]);
      expect(ride.warning.referenceAccuracyMeters, 5);
    });

    test('is judged against the reference learnt with the screen on', () {
      final ride = _Ride();
      expect(ride.ride(30), isEmpty);
      expect(ride.ride(120, accuracy: 11, screenOn: false), [50]);
      // The screen-off fixes did not raise the reference.
      expect(ride.warning.referenceAccuracyMeters, closeTo(4, 0.01));
      ride.fix(accuracy: 11);
      expect(ride.warning.signalPoor, isTrue);
    });

    test('a poor screen-on start does not make screen-off 10-11 m normal', () {
      // Field test 03.12.2026, 15:58: the screen-on fixes at the start had
      // 10 m and set the reference, so the screen-off ride at 10-11 m never
      // warned.
      final ride = _Ride();
      expect(ride.ride(3, accuracy: 10), isEmpty);
      expect(ride.warning.referenceAccuracyMeters, 10);
      expect(ride.ride(60, accuracy: 11, screenOn: false), [23]);
      expect(ride.warning.poorReason, 'accuracy 11 m, reference 5 m');
      // With the screen on, the learnt reference still applies.
      expect(ride.ride(3, accuracy: 11), isEmpty);
      expect(ride.warning.signalPoor, isFalse);
    });

    test('warns only once per screen-off phase', () {
      final ride = _Ride();
      ride.ride(30);
      expect(ride.ride(100, accuracy: 11, screenOn: false), [50]);
      // Screen on with a good signal, then off again: a new phase, which
      // warns again once the pause after the last warning is over.
      expect(ride.ride(3), isEmpty);
      expect(ride.ride(300, accuracy: 11, screenOn: false), [350]);
    });

    test('switching it on during a lasting poor signal warns again after 5 min',
        () {
      final ride = _Ride();
      ride.ride(30);
      expect(ride.ride(15 * 60, accuracy: 11, screenOn: false), [50]);
      final on = ride.second;
      expect(ride.fix(accuracy: 11), isTrue, reason: 'second $on');
    });

    test('switching the screen keeps the pause between warnings', () {
      final ride = _Ride();
      ride.ride(30);
      expect(ride.ride(30, accuracy: 11, screenOn: false), [50]);
      for (var i = 0; i < 8; i++) {
        ride.fix(accuracy: 11);
        expect(ride.ride(29, accuracy: 11, screenOn: false), isEmpty,
            reason: 'within 5 minutes');
      }
      ride.fix(accuracy: 11);
      // 5 minutes after 50 s, in a new screen-off phase.
      expect(ride.ride(60, accuracy: 11, screenOn: false), [350]);
    });
  });

  test('with the screen on at most one warning per 5 minutes', () {
    final ride = _Ride();
    ride.ride(30);
    expect(ride.ride(25, accuracy: 15), [50]);
    expect(ride.ride(10), isEmpty);
    expect(ride.ride(60, accuracy: 15), isEmpty, reason: 'within the pause');
    expect(ride.ride(200), isEmpty);
    expect(ride.ride(60, accuracy: 15), [350]);
  });

  test('a phone that is always less accurate with the screen on does not warn',
      () {
    final ride = _Ride();
    expect(ride.ride(600, accuracy: 12), isEmpty);
  });

  test('leaving the route and standing do not warn', () {
    final ride = _Ride();
    ride.ride(30);
    expect(ride.ride(60, accuracy: 15, offRoute: true), isEmpty);
    expect(ride.ride(60, accuracy: 15, speed: 0, moved: 0, riding: false),
        isEmpty);
    // Standing paused the episode; riding on, the poor signal counts.
    expect(ride.ride(1, accuracy: 15), [150]);
  });

  test('logs the signal transitions without coordinates', () {
    final ride = _Ride();
    ride.ride(30);
    ride.fix(accuracy: 15);
    expect(ride.warning.note, 'GPS signal poor: accuracy 15 m, reference 4 m');
    ride.ride(9, accuracy: 15);
    ride.ride(2);
    expect(ride.warning.note, isNull);
    ride.fix();
    expect(ride.warning.note, 'GPS signal good again after 12 s');
  });

  test('reset forgets the previous ride', () {
    final ride = _Ride();
    ride.ride(30);
    expect(ride.ride(25, accuracy: 15), [50]);
    ride.warning.reset();
    expect(ride.warning.referenceAccuracyMeters, 5);
    expect(ride.ride(30, accuracy: 15, screenOn: false), [75]);
  });

  test('texts', () {
    expect(GpsQualityWarning.message(english: false),
        'GPS-Position ungenau. Ansagen können verspätet kommen.');
    expect(GpsQualityWarning.message(english: true),
        'GPS position imprecise. Directions may come late.');
  });
}
