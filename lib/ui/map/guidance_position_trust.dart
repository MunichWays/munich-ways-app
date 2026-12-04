import 'dart:math';

/// How far the latest fixes can be trusted for turn-prompt timing.
///
/// Android can deliver fresh fixes that drift 15-50 m beside the rider while
/// standing, or lag behind under bridges and in street canyons, notably with
/// the screen off. Matched route progress then freezes and later jumps, so
/// turn prompts come late or describe a turn already taken.
///
/// This tracker never changes matching, off-route detection or rerouting.
/// It only provides:
/// - [stationary]: Doppler speed says the rider stands; drift is not travel.
/// - [estimatedProgress]: while fixes are degraded, progress continues along
///   the route at the measured, or at least a usual riding, speed.
/// - [unreliable]: shortly after lagging or jumping fixes; reminders with a
///   distance are skipped ("rather nothing than wrong"), the distance-free
///   approach and the immediate turn prompt remain.
/// - [positionConsistent]: fixes match the measured speed and the usual
///   accuracy; a recalculation should start only from such a position.
class GuidancePositionTrust {
  /// Doppler speed below this is standing (traffic light, waiting).
  static const double stationarySpeed = 0.5;

  /// A matched fix farther than this from the route line is degraded.
  static const double degradedRouteDistanceMeters = 12;

  /// Moving at least this fast without matched progress is a frozen fix.
  static const double frozenSpeed = 1.0;

  /// Consecutive frozen fixes before the match is considered degraded.
  static const int frozenFixesBeforeDegraded = 2;

  /// Dead reckoning never runs farther or longer than this.
  static const double maximumEstimateAheadMeters = 80;
  static const Duration maximumEstimateDuration = Duration(seconds: 20);

  /// Distance prompts stay suppressed this long after the last lagging fix.
  static const Duration unreliableHold = Duration(seconds: 6);

  /// A degraded fix whose matched progress advances at least this share of
  /// the Doppler distance is merely offset beside the route (screen off, a
  /// cycle path beside the road), not lagging. Field test 01.12.2026: fixes
  /// 12-23 m beside the route for up to 40 s progressed at riding speed.
  static const double plausibleProgressShare = 0.5;

  /// Accuracy this much worse than usual on the ride, and at least
  /// [suspectAccuracyMeters], is suspect.
  static const double accuracyRiseMeters = 4;
  static const double suspectAccuracyMeters = 10;

  /// Under a bridge Android keeps reporting fresh fixes that lag behind, with
  /// a worse accuracy and less than this share of the usual riding speed.
  /// Only then are distance prompts skipped: a poor accuracy alone (street
  /// canyon) keeps them, as the rider would otherwise get no advance notice.
  static const double laggingSpeedShare = 0.5;

  /// A lag holds only briefly: once it is over, the fixes are current again
  /// (field test: the correct prompt right after an underpass must remain).
  static const Duration accuracySuspectHold = Duration(seconds: 2);

  /// A fix farther from the previous one than the measured speed explains,
  /// by more than this or by more than double, is a jump.
  static const double jumpToleranceMeters = 4;

  /// Consecutive consistent fixes before a position counts as consistent.
  static const int consistentFixesRequired = 3;

  /// An accuracy of at least [suspectAccuracyMeters] and more than
  /// [accuracyRiseMeters] worse than [referenceAccuracyMeters].
  static bool accuracyClearlyWorse(
          double horizontalAccuracyMeters, double referenceAccuracyMeters) =>
      horizontalAccuracyMeters >= suspectAccuracyMeters &&
      horizontalAccuracyMeters > referenceAccuracyMeters + accuracyRiseMeters;

  /// A fix farther from the previous one than the measured speed explains
  /// within [seconds], by more than [jumpToleranceMeters] or double.
  static bool jumpedBeyondSpeed({
    required double movedMeters,
    required double speedMetersPerSecond,
    required double seconds,
  }) {
    if (seconds <= 0) return false;
    final expected = speedMetersPerSecond * seconds;
    return movedMeters > expected + max(jumpToleranceMeters, expected);
  }

  bool _active = false;
  bool _speedSeen = false;
  double? _typicalSpeed;
  double? _usualAccuracy;
  DateTime? _lastFixAt;
  double? _lastMeasured;
  int _slowFixes = 0;
  int _frozenFixes = 0;
  double? _trustedProgress;
  double? _estimate;
  DateTime? _degradedSince;
  double _estimateSeconds = 0;
  DateTime? _stationarySince;
  DateTime? _unreliableUntil;
  int _consistentFixes = 0;
  DateTime? _inconsistentSince;

  /// Whether fixes are observed for the current route (app navigation).
  bool get active => _active;

  /// Doppler-confirmed standstill. Only once the device has reported a
  /// riding speed, so a device without speed values is never "standing".
  bool get stationary => _active && _speedSeen && _slowFixes >= 2;

  bool get degraded => _active && _degradedSince != null;

  bool get unreliable {
    final at = _lastFixAt;
    final until = _unreliableUntil;
    return _active && at != null && until != null && !at.isAfter(until);
  }

  /// The last fixes agree with the measured speed and usual accuracy.
  /// Independent of the route, so it also holds beside or off the route.
  bool get positionConsistent => _consistentFixes >= consistentFixesRequired;

  /// Dead-reckoned progress while degraded, otherwise null.
  double? get estimatedProgress => degraded ? _estimate : null;

  /// New route or re-anchored progress. Keeps the learnt riding speed.
  void reset() {
    _active = false;
    _lastFixAt = null;
    _lastMeasured = null;
    _slowFixes = 0;
    _frozenFixes = 0;
    _trustedProgress = null;
    _estimate = null;
    _degradedSince = null;
    _stationarySince = null;
    _unreliableUntil = null;
  }

  /// Navigation ended: also forget the riding speed of this trip.
  void clear() {
    reset();
    _speedSeen = false;
    _typicalSpeed = null;
    _usualAccuracy = null;
    _consistentFixes = 0;
    _inconsistentSince = null;
  }

  /// Feeds one fix, matched within the local progress window. Without a
  /// usable match ([measuredProgress] null: wrong direction, big junction),
  /// only the standstill is tracked. Returns a coordinate-free transition
  /// note for diagnostic logs.
  String? observe({
    required DateTime fixTime,
    required double? measuredProgress,
    double distanceFromRoute = double.infinity,
    bool ambiguous = false,
    required double speedMetersPerSecond,
    required double horizontalAccuracyMeters,
    double? movedMeters,
  }) {
    final previousAt = _lastFixAt;
    if (previousAt != null && !fixTime.isAfter(previousAt)) return null;
    _active = true;
    final speedKnown =
        speedMetersPerSecond.isFinite && speedMetersPerSecond >= 0;
    final speed = speedKnown ? speedMetersPerSecond : 0.0;
    if (speed >= 1.5) _speedSeen = true;
    final seconds = previousAt == null
        ? 0.0
        : min(2.0, fixTime.difference(previousAt).inMilliseconds / 1000);
    final previousMeasured = _lastMeasured;
    final advanced = previousMeasured == null || measuredProgress == null
        ? null
        : measuredProgress - previousMeasured;
    _lastFixAt = fixTime;
    _lastMeasured = measuredProgress;

    // Unmatched, or re-anchored behind (recovery, resume): restart later.
    if (measuredProgress == null || (advanced != null && advanced < -1)) {
      _trustedProgress = null;
      _estimate = null;
      _degradedSince = null;
      _unreliableUntil = null;
      _frozenFixes = 0;
    }

    final wasStationary = stationary;
    _slowFixes = speedKnown && speed < stationarySpeed ? _slowFixes + 1 : 0;
    String? note;
    final fromRoute = distanceFromRoute.isFinite
        ? ', from route ${distanceFromRoute.toStringAsFixed(1)} m'
        : '';
    if (stationary && !wasStationary) {
      _stationarySince = fixTime;
      note = 'standstill started$fromRoute';
    } else if (!stationary && wasStationary) {
      final since = _stationarySince;
      note = 'standstill ended'
          '${since == null ? '' : ' after ${fixTime.difference(since).inSeconds} s'}'
          '$fromRoute';
      _stationarySince = null;
    }

    // Consistency, independent of the route: no jump beyond the measured
    // speed and no accuracy clearly worse than usual on this ride.
    final usualAccuracy = _usualAccuracy;
    final accuracyWorse = usualAccuracy != null &&
        accuracyClearlyWorse(horizontalAccuracyMeters, usualAccuracy);
    final jumped = movedMeters != null &&
        jumpedBeyondSpeed(
            movedMeters: movedMeters,
            speedMetersPerSecond: speed,
            seconds: seconds);
    final consistent = !accuracyWorse &&
        !jumped &&
        horizontalAccuracyMeters.isFinite &&
        horizontalAccuracyMeters <= 20;
    final wasConsistent = positionConsistent;
    _consistentFixes = consistent ? _consistentFixes + 1 : 0;
    String? consistencyNote;
    if (!consistent && _inconsistentSince == null) {
      _inconsistentSince = fixTime;
      consistencyNote = jumped
          ? 'position inconsistent: moved ${movedMeters.toStringAsFixed(1)} m '
              'at ${speed.toStringAsFixed(1)} m/s'
          : 'position inconsistent: accuracy '
              '${horizontalAccuracyMeters.toStringAsFixed(0)} m'
              '${usualAccuracy == null ? '' : ', usually ${usualAccuracy.toStringAsFixed(0)} m'}';
    } else if (positionConsistent && !wasConsistent) {
      final since = _inconsistentSince;
      if (since != null) {
        consistencyNote = 'position consistent again after '
            '${fixTime.difference(since).inSeconds} s';
      }
      _inconsistentSince = null;
    }
    if (consistencyNote != null) {
      note = note == null ? consistencyNote : '$note; $consistencyNote';
    }
    if (measuredProgress == null) return note;

    final moving = speed >= frozenSpeed;
    _frozenFixes =
        moving && advanced != null && advanced >= -1 && advanced < 0.5
            ? _frozenFixes + 1
            : 0;
    final beside = ambiguous ||
        distanceFromRoute > degradedRouteDistanceMeters ||
        !horizontalAccuracyMeters.isFinite ||
        horizontalAccuracyMeters > 20;
    final isDegraded = beside || _frozenFixes >= frozenFixesBeforeDegraded;

    final typical = _typicalSpeed;
    final lagging = accuracyWorse &&
        !stationary &&
        typical != null &&
        speed < typical * laggingSpeedShare;
    if (lagging) {
      final until = fixTime.add(accuracySuspectHold);
      final current = _unreliableUntil;
      if (current == null || until.isAfter(current)) _unreliableUntil = until;
    }

    if (!isDegraded) {
      if (!accuracyWorse && horizontalAccuracyMeters.isFinite) {
        _usualAccuracy = usualAccuracy == null
            ? horizontalAccuracyMeters
            : usualAccuracy * 0.9 + horizontalAccuracyMeters * 0.1;
      }
      if (_degradedSince != null) {
        final estimate = _estimate;
        note = 'position recovered after '
            '${fixTime.difference(_degradedSince!).inSeconds} s'
            '${estimate == null ? '' : ', estimate ${estimate.round()} m vs '
                'measured ${measuredProgress.round()} m'}';
      }
      _degradedSince = null;
      _estimate = null;
      _trustedProgress = measuredProgress;
      if (speed >= 2) {
        _typicalSpeed = typical == null ? speed : typical * 0.9 + speed * 0.1;
      }
      return note;
    }

    if (_degradedSince == null) {
      _degradedSince = fixTime;
      _estimateSeconds = 0;
      _estimate = max(_trustedProgress ?? measuredProgress, measuredProgress);
      note = 'position degraded: '
          '${beside ? 'from route ${distanceFromRoute.toStringAsFixed(1)} m' : 'progress frozen'}'
          '${ambiguous ? ', ambiguous' : ''}, '
          'speed ${speed.toStringAsFixed(1)} m/s';
    }
    // Only lag (progress behind the measured speed) or a jump makes the
    // distance unreliable; an offset fix with plausible progress does not.
    final plausibleProgress = _frozenFixes == 0 &&
        advanced != null &&
        seconds > 0 &&
        advanced >= speed * seconds * plausibleProgressShare;
    if (!stationary && (jumped || !plausibleProgress)) {
      _unreliableUntil = fixTime.add(unreliableHold);
    }
    if (!stationary) {
      // Not while standing: drift must not count as travel.
      final riding = speed >= frozenSpeed && typical != null
          ? max(speed, typical * 0.7)
          : speed;
      final base = max(_estimate ?? measuredProgress, measuredProgress);
      // Riding time only: a long wait at a light must not use up the budget.
      _estimateSeconds += seconds;
      final withinTime = _estimateSeconds <= maximumEstimateDuration.inSeconds;
      final limit =
          (_trustedProgress ?? measuredProgress) + maximumEstimateAheadMeters;
      _estimate = withinTime
          ? max(measuredProgress, min(base + riding * seconds, limit))
          : base;
    }
    return note;
  }

  /// Coordinate-free state for the per-fix diagnostic line.
  String get diagnostics {
    if (!_active) return 'trust inactive';
    final parts = <String>[
      if (stationary) 'standing',
      if (degraded)
        'degraded ${_lastFixAt!.difference(_degradedSince!).inSeconds} s'
            '${_estimate == null ? '' : ', estimate ${_estimate!.round()} m'}',
      if (unreliable && !degraded) 'unreliable',
      if (_typicalSpeed != null)
        'usual ${_typicalSpeed!.toStringAsFixed(1)} m/s',
      if (_usualAccuracy != null)
        'usual accuracy ${_usualAccuracy!.toStringAsFixed(0)} m',
      if (!positionConsistent) 'inconsistent',
    ];
    return parts.isEmpty ? 'trusted' : parts.join(', ');
  }
}
