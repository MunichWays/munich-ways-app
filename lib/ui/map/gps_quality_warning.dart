import 'dart:math';

import 'package:munich_ways/ui/map/guidance_position_trust.dart';

/// Tells the rider once that turn prompts may come late while the GPS signal
/// stays poor (field test 02.12.2026): knowing it, the rider can watch for
/// the turn instead of relying on the prompt timing.
///
/// Prompt timing is deliberately not moved: the real position can be ahead
/// of or behind the reported one.
///
/// Only the signal itself counts: an accuracy above [maximumAccuracyMeters]
/// or clearly worse than the reference, or a jump that the measured speed
/// cannot explain. The distance from the route does not: the app cannot tell
/// a poor fix from a rider on a sidewalk, on a cycle path beside the road or
/// on an own way back to a recalculated route (#316, field test 03.12.2026).
///
/// The reference accuracy is learnt with the screen on only. With the screen
/// off, phones report about 10-13 m instead of 4 m and prompts come late more
/// often, so screen-off fixes are compared with at most
/// [defaultReferenceAccuracyMeters]: a first screen-on fix of 10 m at the
/// start of a ride must not make the whole screen-off ride look normal (field
/// test 03.12.2026, 15:58). Before any screen-on fix the reference is
/// [defaultReferenceAccuracyMeters].
///
/// Only a lasting episode while riding counts; leaving the route has its own
/// messages, and standing is no travel. At most one warning per [cooldown];
/// with the screen off only one per screen-off phase.
class GpsQualityWarning {
  GpsQualityWarning({
    this.poorFor = const Duration(seconds: 20),
    this.cooldown = const Duration(minutes: 5),
  });

  /// Typical accuracy with the screen on in the field tests.
  static const double defaultReferenceAccuracyMeters = 5;

  /// A fix less accurate than this is poor whatever the reference.
  static const double maximumAccuracyMeters = 20;

  final Duration poorFor;
  final Duration cooldown;

  double? _referenceAccuracy;
  DateTime? _lastFixAt;
  int _goodFixes = GuidancePositionTrust.consistentFixesRequired;
  String? _poorReason;
  DateTime? _signalPoorSince;
  String? _note;
  DateTime? _poorSince;
  DateTime? _lastWarning;
  bool _warnedWhileScreenOff = false;

  /// Accuracy the fixes are compared with.
  double get referenceAccuracyMeters =>
      _referenceAccuracy ?? defaultReferenceAccuracyMeters;

  /// The last fixes are poor; consecutive good fixes end it.
  bool get signalPoor =>
      _goodFixes < GuidancePositionTrust.consistentFixesRequired;

  /// Why the signal is poor, coordinate-free; null while it is good.
  String? get poorReason => signalPoor ? _poorReason : null;

  /// Coordinate-free signal transition of the last [update], for the log.
  String? get note => _note;

  /// Whether to warn now. Call once per fix during app navigation.
  bool update({
    required DateTime now,
    required double horizontalAccuracyMeters,
    required double speedMetersPerSecond,
    double? movedMeters,
    required bool screenOn,
    required bool riding,
    required bool offRoute,
  }) {
    _note = null;
    final previousAt = _lastFixAt;
    if (previousAt != null && !now.isAfter(previousAt)) return false;
    _lastFixAt = now;
    if (screenOn) _warnedWhileScreenOff = false;
    _observeSignal(
      now: now,
      seconds: previousAt == null
          ? 0
          : min(2.0, now.difference(previousAt).inMilliseconds / 1000),
      accuracy: horizontalAccuracyMeters,
      speed: speedMetersPerSecond.isFinite && speedMetersPerSecond >= 0
          ? speedMetersPerSecond
          : 0,
      movedMeters: movedMeters,
      screenOn: screenOn,
    );

    if (!signalPoor || offRoute) {
      _poorSince = null;
      return false;
    }
    // Standing pauses the episode without ending it.
    final since = _poorSince ??= now;
    if (!riding || now.difference(since) < poorFor) return false;
    final last = _lastWarning;
    if (last != null && now.difference(last) < cooldown) return false;
    if (!screenOn && _warnedWhileScreenOff) return false;
    _lastWarning = now;
    _poorSince = null;
    if (!screenOn) _warnedWhileScreenOff = true;
    return true;
  }

  void _observeSignal({
    required DateTime now,
    required double seconds,
    required double accuracy,
    required double speed,
    required double? movedMeters,
    required bool screenOn,
  }) {
    final usable = accuracy.isFinite && accuracy <= maximumAccuracyMeters;
    // As the position trust: the first screen-on fix sets the reference, so
    // a phone that is always less accurate does not warn on every ride.
    if (screenOn && usable && _referenceAccuracy == null) {
      _referenceAccuracy = accuracy;
    }
    final learnt = referenceAccuracyMeters;
    final reference =
        screenOn ? learnt : min(learnt, defaultReferenceAccuracyMeters);
    String? reason;
    if (!usable) {
      reason = 'accuracy '
          '${accuracy.isFinite ? accuracy.toStringAsFixed(0) : '-'} m';
    } else if (GuidancePositionTrust.accuracyClearlyWorse(
        accuracy, reference)) {
      reason = 'accuracy ${accuracy.toStringAsFixed(0)} m, '
          'reference ${reference.toStringAsFixed(0)} m';
    } else if (movedMeters != null &&
        GuidancePositionTrust.jumpedBeyondSpeed(
            movedMeters: movedMeters,
            speedMetersPerSecond: speed,
            seconds: seconds)) {
      reason = 'moved ${movedMeters.toStringAsFixed(1)} m '
          'at ${speed.toStringAsFixed(1)} m/s';
    }
    // Learn with the screen on only, and not from clearly worse fixes: a
    // screen-off ride or a lasting poor episode must not raise it.
    if (screenOn && usable && reason == null) {
      _referenceAccuracy = learnt * 0.9 + accuracy * 0.1;
    }

    final wasPoor = signalPoor;
    if (reason != null) {
      _goodFixes = 0;
      _poorReason = reason;
      if (!wasPoor) {
        _signalPoorSince = now;
        _note = 'GPS signal poor: $reason';
      }
    } else if (wasPoor) {
      _goodFixes++;
      if (!signalPoor) {
        final since = _signalPoorSince;
        _note = 'GPS signal good again'
            '${since == null ? '' : ' after ${now.difference(since).inSeconds} s'}';
        _signalPoorSince = null;
      }
    }
  }

  /// New navigation: forget the previous ride.
  void reset() {
    _referenceAccuracy = null;
    _lastFixAt = null;
    _goodFixes = GuidancePositionTrust.consistentFixesRequired;
    _poorReason = null;
    _signalPoorSince = null;
    _note = null;
    _poorSince = null;
    _lastWarning = null;
    _warnedWhileScreenOff = false;
  }

  static String message({required bool english}) => english
      ? 'GPS position imprecise. Directions may come late.'
      : 'GPS-Position ungenau. Ansagen können verspätet kommen.';
}
