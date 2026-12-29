import 'dart:math';
import 'big_junction_guidance.dart';
import 'guidance_position_trust.dart';

import 'package:latlong2/latlong.dart';
import 'package:munich_ways/common/logger_setup.dart';
import 'package:munich_ways/model/big_junction.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/ui/map/navigation_remaining.dart';
import 'package:munich_ways/ui/map/route_overlap.dart';

/// Defers initial guidance until the rider has left a small start area.
///
/// This gate deliberately knows nothing about route direction or off-route
/// state. Once the distance is reached it stays open, leaving all subsequent
/// behavior to the regular guidance and rerouting flow.
class NavigationStartGate {
  NavigationStartGate({this.minimumDistanceFromStartMeters = 25});

  final double minimumDistanceFromStartMeters;

  LatLng? _start;
  bool _released = false;
  double _distanceFromStartMeters = 0;

  void release() => _released = true;

  bool get released => _released;
  double get distanceFromStartMeters => _distanceFromStartMeters;

  void reset([LatLng? start]) {
    _start = start;
    _released = false;
    _distanceFromStartMeters = 0;
  }

  bool isWaiting(LatLng position) {
    if (_released) return false;
    final start = _start;
    if (start == null) {
      _start = position;
      return true;
    }
    _distanceFromStartMeters = const Distance().as(
      LengthUnit.Meter,
      start,
      position,
    );
    if (_distanceFromStartMeters >= minimumDistanceFromStartMeters) {
      _released = true;
    }
    return !_released;
  }
}

/// Distinguishes intentional map-only guidance from an ambiguous route match.
///
/// User-facing text is deliberately not used as state because copy and
/// localization can change independently of navigation behavior.
enum VoiceGuidanceMapReason {
  ambiguousPosition,
  overlappingRoute,
  navigationStart,
  noInstruction,
  trackingInterrupted,
}

enum VoiceGuidanceStallReason {
  ambiguousPosition,
  missingInstruction,
  offRoute,
}

VoiceGuidanceStallReason? recoverableGuidanceStall(
  VoiceGuidanceDisplay? display, {
  required bool voiceGuidanceAvailable,
  bool offRoute = false,
  bool healthyMapProgress = false,
}) {
  if (offRoute) return VoiceGuidanceStallReason.offRoute;
  if (display?.mapReason == VoiceGuidanceMapReason.ambiguousPosition) {
    return VoiceGuidanceStallReason.ambiguousPosition;
  }
  if ((display == null ||
          display.mapReason == VoiceGuidanceMapReason.noInstruction) &&
      voiceGuidanceAvailable &&
      !healthyMapProgress) {
    return VoiceGuidanceStallReason.missingInstruction;
  }
  return null;
}

/// One accuracy-aware movement source for off-route and stalled guidance.
/// Rebase after lost GPS or a jump without counting the gap as ridden distance.
class NavigationMotionTracker {
  LatLng? _anchor;
  double _anchorAccuracy = 0;
  DateTime? _lastFixAt;
  DateTime? _lastMovementAt;
  double? _movementBearing;
  LatLng? _movementStart;
  bool _directionRecoveryPending = false;
  double? _recoveryBearing;
  NavigationMotionSample latest = const NavigationMotionSample();

  LatLng? get movementStart => _movementStart;

  /// Whether the current bearing may establish a new wrong-direction episode.
  /// An unconfirmed bearing may still clear an existing warning on recovery.
  bool get directionConfirmed => !_directionRecoveryPending;

  double? bearingAt(DateTime now) =>
      _lastFixAt != null && !now.isBefore(_lastFixAt!) && isMovingAt(now)
          ? _movementBearing
          : null;

  bool isMovingAt(DateTime now) =>
      latest.moving &&
      _lastMovementAt != null &&
      now.difference(_lastMovementAt!) <= const Duration(seconds: 8);

  void reset() {
    _anchor = null;
    _lastFixAt = null;
    _lastMovementAt = null;
    _movementBearing = null;
    _movementStart = null;
    _directionRecoveryPending = false;
    _recoveryBearing = null;
    latest = const NavigationMotionSample();
  }

  NavigationMotionSample update(LatLng position, double accuracy,
      {required DateTime now}) {
    if (!accuracy.isFinite ||
        accuracy < 0 ||
        accuracy > 50 ||
        !position.latitude.isFinite ||
        !position.longitude.isFinite) {
      reset();
      _directionRecoveryPending = true;
      return latest;
    }
    final previousFix = _lastFixAt;
    if (previousFix != null && !now.isAfter(previousFix)) {
      return const NavigationMotionSample();
    }
    final elapsed =
        previousFix == null ? Duration.zero : now.difference(previousFix);
    _lastFixAt = now;
    final anchor = _anchor;
    final distance = anchor == null
        ? 0.0
        : const Distance().as(LengthUnit.Meter, anchor, position);
    if (anchor == null ||
        elapsed > const Duration(seconds: 20) ||
        distance > 200) {
      if (anchor != null) {
        _directionRecoveryPending = true;
        _recoveryBearing = null;
      }
      _anchor = position;
      _anchorAccuracy = accuracy;
      _lastMovementAt = null;
      return latest = const NavigationMotionSample();
    }
    final threshold = (max(_anchorAccuracy, accuracy) * 1.5).clamp(8.0, 25.0);
    var confirmed = 0.0;
    if (distance >= threshold) {
      confirmed = distance;
      _movementBearing = const Distance().bearing(anchor, position);
      if (_directionRecoveryPending) {
        // The first displacement after lost tracking can be GPS correcting
        // its new anchor, including a correction against the rider's travel.
        // Confirm direction with a second, agreeing movement. Motion itself
        // remains available immediately for camera and recovery decisions.
        final previousBearing = _recoveryBearing;
        if (previousBearing != null &&
            ((_movementBearing! - previousBearing + 540) % 360 - 180).abs() <
                60) {
          _directionRecoveryPending = false;
          _recoveryBearing = null;
        } else {
          _recoveryBearing = _movementBearing;
        }
      }
      _movementStart = anchor;
      _anchor = position;
      _anchorAccuracy = accuracy;
      _lastMovementAt = now;
    }
    final moving = _lastMovementAt != null &&
        now.difference(_lastMovementAt!) <= const Duration(seconds: 8);
    return latest = NavigationMotionSample(
      moving: moving,
      confirmedMeters: confirmed,
      movingDuration: moving ? elapsed : Duration.zero,
    );
  }
}

class NavigationMotionSample {
  const NavigationMotionSample(
      {this.moving = false,
      this.confirmedMeters = 0,
      this.movingDuration = Duration.zero});
  final bool moving;
  final double confirmedMeters;
  final Duration movingDuration;
}

class GuidanceRecoveryResult {
  const GuidanceRecoveryResult(this.display, {required this.requiresReroute});
  final VoiceGuidanceDisplay? display;
  final bool requiresReroute;
}

/// The existing off-route timer and a failed request can both need resuming.
/// This decision does not own additional timers or navigation state.
bool automaticRerouteRecoveryDue(
        {required bool navigationActive,
        required bool automaticEnabled,
        required bool suspended,
        required bool inFlight,
        required bool freshFix,
        required bool moving,
        required bool destinationReached,
        required bool committedTimerElapsed,
        required DateTime? retryAt,
        required DateTime now}) =>
    navigationActive &&
    automaticEnabled &&
    !suspended &&
    !inFlight &&
    freshFix &&
    moving &&
    !destinationReached &&
    (retryAt != null ? !now.isBefore(retryAt) : committedTimerElapsed);

/// Requires persistently stalled guidance and movement before recovery.
///
/// Time prevents a transient bridge, ramp or noisy fix from triggering a
/// recalculation. Confirmed movement prevents the same while waiting in place.
class StalledGuidanceRecoveryGate {
  StalledGuidanceRecoveryGate({
    this.minimumDuration = const Duration(seconds: 30),
    this.minimumMovementMeters = 25,
  });

  final Duration minimumDuration;
  final double minimumMovementMeters;

  bool _active = false;
  Duration _movingDuration = Duration.zero;
  double _confirmedMovementMeters = 0;

  void reset() {
    _active = false;
    _movingDuration = Duration.zero;
    _confirmedMovementMeters = 0;
  }

  bool update({
    required bool stalled,
    required NavigationMotionSample motion,
  }) {
    if (!stalled) {
      reset();
      return false;
    }

    if (!_active) {
      _active = true;
      return false;
    }
    _confirmedMovementMeters += motion.confirmedMeters;
    _movingDuration += motion.movingDuration;
    if (_movingDuration < minimumDuration ||
        !motion.moving ||
        _confirmedMovementMeters < minimumMovementMeters) {
      return false;
    }
    reset();
    return true;
  }
}

/// Turns OSRM maneuvers and GPS positions into one-shot spoken instructions.
///
/// Distances are measured along the route, rather than directly to the
/// junction, so nearby parallel roads do not trigger an instruction early.
class VoiceGuidance {
  // GPS positions have no OSM layer/level information. On ramps, bridges and
  // spirals a later route section can therefore be only a few metres away in
  // 2D. Keep matching local to the established progress so navigation does
  // not jump from the lower section to the section above it.
  static const double _maximumProgressJumpMeters = 120;

  /// Matched progress before the reviewed exit boundary from which a turn
  /// just beyond it may be announced while the crossing is still active.
  static const double _junctionExitHandoverMeters = 5;
  static const double _projectionContinuityToleranceMeters = 6;
  static const double _ambiguousRouteSeparationMeters = 30;

  VoiceGuidance({
    this.approachDistanceMeters = 60,
    // Field test 01.12.2026: a GPS jump can skip a 40-60 m window entirely.
    // The distance-free approach prompt still fits 25 m before the turn.
    this.minimumApproachDistanceMeters = 25,
    this.nowDistanceMeters = 15,
    this.maximumRouteDistanceMeters = 25,
    this.arrivalDistanceMeters = 25,
    this.lookAheadSeconds = 2,
    this.maximumLookAheadMeters = 15,
    this.speechLeadSeconds = 1,
    this.maximumSpeechLookAheadMeters = 30,
    this.closeManeuverDistanceMeters = 35,
    this.linkedManeuverDistanceMeters = 75,
    this.offRouteUpdatesBeforeWarning = 10,
    this.announceOffRouteWarning = true,
  });

  final double approachDistanceMeters;
  final double minimumApproachDistanceMeters;
  final double nowDistanceMeters;
  final double maximumRouteDistanceMeters;
  final double arrivalDistanceMeters;
  final double lookAheadSeconds;
  final double maximumLookAheadMeters;
  final double speechLeadSeconds;
  final double maximumSpeechLookAheadMeters;
  final double closeManeuverDistanceMeters;
  final double linkedManeuverDistanceMeters;
  final int offRouteUpdatesBeforeWarning;
  final bool announceOffRouteWarning;

  final BigJunctionGuidance _bigJunction = BigJunctionGuidance();
  final GuidancePositionTrust _trust = GuidancePositionTrust();

  bool get inBigJunction => _bigJunction.quiet;

  /// Doppler-confirmed standstill from [observeFix]. GPS drift while standing
  /// can look like movement and must not start an off-route episode.
  bool get riderStationary => _trust.stationary;

  /// The last fixes agree with the measured speed and usual accuracy. A
  /// recalculation started elsewhere (under a bridge) yields a wrong route.
  bool get positionConsistent => _trust.positionConsistent;

  /// The rider follows the route against its direction.
  bool get wrongDirection => _wrongDirection;

  /// Metres from the matched progress to the next maneuver, null without one.
  double? get nextManeuverDistance =>
      _route == null || _index >= _maneuvers.length
          ? null
          : _maneuvers[_index].routeDistance - _routeProgress;

  /// Confirmed travel direction against the route at the matched [position],
  /// in degrees (0 follows the route, 180 opposes it). Null while the
  /// direction is unknown or the position is not clearly on the route.
  double? travelDeviationFromRoute(LatLng position) {
    final route = _trackingRoute;
    final bearing = _travelBearing;
    if (_route == null || route == null || bearing == null) return null;
    final projection = _projectionAtCurrentProgress(position);
    if (projection.isAmbiguous ||
        projection.distanceFromRoute > maximumRouteDistanceMeters) {
      return null;
    }
    final progress = projection.distanceAlongRoute;
    final routeBearing = const Distance().bearing(
      _pointAlongRoute(route.points, max(0, progress - 10)),
      _pointAlongRoute(route.points, progress + 10),
    );
    return ((bearing - routeBearing + 540) % 360 - 180).abs();
  }

  LatLng? _lastObservedPosition;

  /// Feeds every navigation fix, also with voice off, before [display] and
  /// [update]. Returns a coordinate-free note on trust transitions.
  String? observeFix(
    LatLng position, {
    required DateTime fixTime,
    required double speedMetersPerSecond,
    required double horizontalAccuracyMeters,
  }) {
    final route = _trackingRoute;
    final matched = route != null &&
        !_bigJunction.quiet &&
        !_finalDestinationReached &&
        !_wrongDirection &&
        !_initialRoutePositionPending;
    final projection = matched
        ? _projectOntoRoute(route.points, position,
            minimumDistanceAlongRoute: _routeProgress,
            maximumDistanceAlongRoute:
                _routeProgress + _maximumProgressJumpMeters,
            preferEarlierWithinMeters: _projectionContinuityToleranceMeters)
        : null;
    final previous = _lastObservedPosition;
    _lastObservedPosition = position;
    return _trust.observe(
      fixTime: fixTime,
      movedMeters: previous == null
          ? null
          : const Distance(roundResult: false).distance(previous, position),
      measuredProgress: projection?.distanceAlongRoute,
      distanceFromRoute: projection?.distanceFromRoute ?? double.infinity,
      ambiguous: projection?.isAmbiguous ?? false,
      speedMetersPerSecond: speedMetersPerSecond,
      horizontalAccuracyMeters: horizontalAccuracyMeters,
    );
  }

  /// Progress for prompt timing: predicted from the measured match, or the
  /// dead-reckoned estimate while fixes are degraded. The estimate never
  /// passes the next maneuver by more than 5 m, so it cannot skip one.
  double _timingDistance(
    double measured,
    double speedMetersPerSecond, {
    double additionalSeconds = 0,
    double? maximumMeters,
  }) {
    final predicted = _predictedDistanceAlongRoute(
        measured, speedMetersPerSecond,
        additionalSeconds: additionalSeconds, maximumMeters: maximumMeters);
    final estimate = _trust.estimatedProgress;
    if (estimate == null ||
        estimate <= measured ||
        _index >= _maneuvers.length) {
      return predicted;
    }
    final estimated = _predictedDistanceAlongRoute(
        estimate, speedMetersPerSecond,
        additionalSeconds: additionalSeconds, maximumMeters: maximumMeters);
    return max(predicted, min(estimated, _maneuvers[_index].routeDistance + 5));
  }

  /// Whether a turn may still get its immediate prompt. Prediction runs up
  /// to 30 m ahead; with closely spaced turns (typically right after a
  /// reroute) it passes the next turn between two fixes. A turn the trusted,
  /// measured fix has not reached yet is still ahead of the rider.
  bool _turnStillAhead(double remaining, double measuredRemaining) =>
      remaining >= -5 ||
      (_trust.active && !_trust.unreliable && measuredRemaining >= 0);

  void updateBigJunctionPosition(LatLng position,
      {required DateTime fixTime, required double horizontalAccuracyMeters}) {
    if (_trackingRoute?.bigJunctions.isEmpty ?? true) return;
    final active = _bigJunction.active;
    final projection = active == null
        ? _projectionAtCurrentProgress(position)
        : _projectOntoRoute(_trackingRoute!.points, position,
            minimumDistanceAlongRoute: max(0, active.entryDistance - 15),
            maximumDistanceAlongRoute: active.exitDistance + 120);
    final exit = _bigJunction.observe(position,
        fixTime: fixTime,
        accuracy: horizontalAccuracyMeters,
        progress: projection.distanceAlongRoute,
        distanceFromRoute: projection.distanceFromRoute);
    if (_bigJunction.quiet) {
      _wrongDirection = false;
      _wrongDirectionSpoken = false;
      _offRouteUpdates = 0;
      _offRouteWarningSpoken = false;
    }
    if (exit != null) {
      _routeProgress = max(_routeProgress, exit);
      _advancePastManeuvers(_routeProgress);
      _routeRecoveryPending = false;
    }
  }

  bool isOffRoute(
    LatLng position, {
    double horizontalAccuracyMeters = 0,
  }) {
    if (_finalDestinationReached || _bigJunction.quiet) return false;
    final route = _trackingRoute;
    if (route == null) return false;
    final accuracyAllowance = horizontalAccuracyMeters.isFinite
        ? horizontalAccuracyMeters.clamp(0, maximumRouteDistanceMeters)
        : 0;
    return _projectOntoRoute(
          route.points,
          position,
          minimumDistanceAlongRoute: _routeProgress,
          maximumDistanceAlongRoute:
              _routeProgress + _maximumProgressJumpMeters,
        ).distanceFromRoute >
        maximumRouteDistanceMeters + accuracyAllowance;
  }

  /// Whether the rider is spatially outside the complete route.
  ///
  /// Unlike [isOffRoute], this ignores monotonic guidance progress. It is the
  /// appropriate signal for user-visible route-left and rerouting states: a
  /// corrected GPS fix on an earlier route section must not cause an alert.
  bool isOffRouteForRerouting(
    LatLng position, {
    double horizontalAccuracyMeters = 0,
  }) =>
      _bigJunction.wrongExit ||
      (isOffRoute(
            position,
            horizontalAccuracyMeters: horizontalAccuracyMeters,
          ) &&
          !isOnRouteAnywhere(
            position,
            horizontalAccuracyMeters: horizontalAccuracyMeters,
          ));

  /// Leaving the route this close before a real turn still counts as
  /// missing it (GPS and the corner of the junction); earlier is deliberate.
  /// Field test 01.12.2026: turning off 29-31 m before a turn was reported
  /// as a missed turn.
  static const double missedTurnBeforeMeters = 15;

  /// Whether leaving the route now most likely means a missed turn: a wrong
  /// big-junction exit, or the last matched progress lies at a real turn
  /// (from [missedTurnBeforeMeters] before to 50 m after it, as continuing
  /// straight past a turn keeps the match near the corner). Leaving
  /// elsewhere, e.g. turning off earlier or on a straight section, is often
  /// deliberate and keeps the quieter timing.
  bool leftRouteAtTurn() {
    if (_bigJunction.wrongExit) return true;
    if (_route == null || _bigJunction.quiet) return false;
    for (final target in _maneuvers) {
      final offset = _routeProgress - target.routeDistance;
      if (offset >= -missedTurnBeforeMeters &&
          offset <= 50 &&
          target.maneuver.bigJunction == null &&
          _isRealTurn(target.maneuver)) {
        return true;
      }
    }
    return false;
  }

  /// Whether [position] is close to any part of the route. This deliberately
  /// ignores the current guidance progress and is used only to recover after
  /// an off-route episode, where the rider may rejoin slightly behind the
  /// previous progress window.
  bool isOnRouteAnywhere(
    LatLng position, {
    double horizontalAccuracyMeters = 0,
  }) {
    final route = _trackingRoute;
    if (route == null) return false;
    final accuracyAllowance = horizontalAccuracyMeters.isFinite
        ? horizontalAccuracyMeters.clamp(0, maximumRouteDistanceMeters)
        : 0;
    return _projectOntoRoute(route.points, position).distanceFromRoute <=
        maximumRouteDistanceMeters + accuracyAllowance;
  }

  // Geometry tracking also has to work for BRouter routes, which deliberately
  // have no maneuver guidance but still need automatic off-route rerouting.
  CycleRoute? _trackingRoute;
  CycleRoute? _route;
  List<_GuidanceManeuver> _maneuvers = const [];
  int _index = 0;
  bool _approachSpoken = false;
  bool _nowSpoken = false;
  final Set<String> _straightReminderSpoken = {};
  final Set<int> _spokenArrivals = {};
  int _offRouteUpdates = 0;
  bool _offRouteWarningSpoken = false;
  List<_GuidanceManeuver> _arrivals = const [];
  List<String?> _intermediateDestinationNames = const [];
  int _intermediateArrivalCount = 0;
  double _routeProgress = 0;
  List<_RouteInterval> _overlappingRouteIntervals = const [];
  bool _overlappingRouteWarningSpoken = false;
  bool _finalDestinationReached = false;
  bool _routeRecoveryPending = false;
  bool _initialRoutePositionPending = false;
  bool _wrongDirection = false;

  /// The previous fix also opposed the route at a consistent position.
  bool _wrongDirectionCandidate = false;
  bool _wrongDirectionSpoken = false;
  _FixDiagnostics? _lastFix;
  double? _travelBearing;
  NavigationRemaining? _remainingEstimate;
  DateTime? _lastGuidanceFixAt;
  DateTime? _gpsRecoveryUntil;
  DateTime? _gpsRecoveryCandidateAt;
  LatLng? _gpsRecoveryCandidate;
  double? _gpsRecoveryProgress;
  double _gpsRecoveryAccuracy = 0;

  /// Uses confirmed GPS displacement, never the device compass at rest.
  /// Evaluate once per fix, also after route replacement, before any guidance
  /// pass. Matching an earlier point must not be mistaken for forward travel.
  void updateTravelDirection(LatLng position, double? movementBearing,
      {LatLng? movementStart, bool directionConfirmed = true}) {
    // Refreshed every fix: null while stationary or during direction recovery.
    _travelBearing = directionConfirmed &&
            movementBearing != null &&
            movementBearing.isFinite
        ? movementBearing
        : null;
    final route = _route;
    if (route == null ||
        _bigJunction.quiet ||
        _finalDestinationReached ||
        movementBearing == null ||
        !movementBearing.isFinite) return;
    final projection = _projectOntoRoute(route.points, position,
        preferEarlierWithinMeters: _projectionContinuityToleranceMeters,
        preferClosest: true,
        includeBearing: true);
    if (_isOverlappingProgress(projection.distanceAlongRoute)) {
      _wrongDirection = false;
      _wrongDirectionSpoken = false;
      return;
    }
    if (projection.isAmbiguous ||
        projection.distanceFromRoute > maximumRouteDistanceMeters ||
        !projection.bearing.isFinite) return;
    final difference =
        ((movementBearing - projection.bearing + 540) % 360 - 180).abs();
    final origin =
        movementStart != null && (difference > 120 || _wrongDirection)
            ? _projectOntoRoute(route.points, movementStart,
                preferEarlierWithinMeters: _projectionContinuityToleranceMeters,
                preferClosest: true,
                includeBearing: true)
            : null;
    final usableOrigin = origin != null &&
        !origin.isAmbiguous &&
        origin.distanceFromRoute <= maximumRouteDistanceMeters &&
        origin.bearing.isFinite;
    final originBearing = origin?.bearing;
    final originProgress = origin?.distanceAlongRoute;
    if (difference > 120) {
      if (!directionConfirmed) return;
      if (movementStart != null) {
        // Displacement across a sharp bend can oppose the outgoing segment
        // while correctly following the incoming one. Both ends must agree.
        if (!usableOrigin ||
            originBearing == null ||
            ((movementBearing - originBearing + 540) % 360 - 180).abs() <=
                120) {
          return;
        }
      }
      if (!_wrongDirection && _trust.active) {
        // Field test 01.12.2026: one fix jumping back to the route start
        // asked to turn around. Two fixes in a row at a consistent position.
        final confirmed = _wrongDirectionCandidate && _trust.positionConsistent;
        _wrongDirectionCandidate = _trust.positionConsistent;
        if (!confirmed) return;
      }
      if (!_wrongDirection) {
        log.i('Navigation: wrong direction detected, '
            'deviation ${difference.round()} deg, '
            'progress ${projection.distanceAlongRoute.round()} m');
      }
      _wrongDirection = true;
      _wrongDirectionCandidate = false;
      return;
    }
    _wrongDirectionCandidate = false;
    if (_wrongDirection &&
        (difference < 60 ||
            (usableOrigin &&
                originProgress != null &&
                projection.distanceAlongRoute - originProgress >
                    _projectionContinuityToleranceMeters))) {
      // After returning to a missed junction, the movement bearing can still
      // describe the approach from the wrong side. Clear the old warning once
      // an unambiguous match advances along the outgoing leg, even before the
      // movement tracker has travelled far enough to replace that bearing.
      // Field test: cleared while waiting at a light on the way back. The
      // reason distinguishes a matching bearing from apparent advance.
      log.i('Navigation: wrong direction cleared, '
          'progress ${projection.distanceAlongRoute.round()} m, '
          'reason ${difference < 60 ? 'bearing' : 'advance'}, '
          'deviation ${difference.round()} deg, '
          'origin ${usableOrigin ? '${originProgress?.round()} m' : '-'}, '
          'from route ${projection.distanceFromRoute.toStringAsFixed(1)} m');
      _wrongDirection = false;
      _wrongDirectionSpoken = false;
      // The rider can have travelled backwards past already consumed turns.
      // Resume at the actual position after turning, preserving stop arrivals.
      resumeAt(position);
    }
  }

  static String _turnAroundMessage(bool english) => english
      ? 'When safe, turn around.'
      : 'Bitte wenden, sobald es sicher möglich ist.';

  String? _announceWrongDirection(bool english, {bool repeat = false}) {
    if (_wrongDirectionSpoken && !repeat) return null;
    _wrongDirectionSpoken = true;
    return _turnAroundMessage(english);
  }

  /// Snapshot from the regular display pass, without another projection.
  NavigationRemaining? get remainingEstimate => _remainingEstimate;

  /// Coordinate-free guidance state for local diagnostic logs.
  String get guidanceDiagnostics {
    final next = _index < _maneuvers.length ? _maneuvers[_index] : null;
    final target = next == null
        ? 'none'
        : '${next.maneuver.type}/${next.maneuver.modifier ?? '-'} '
            'at ${next.routeDistance.round()} m';
    return 'progress ${_routeProgress.round()} m, next $target'
        '${_wrongDirection ? ', wrong direction' : ''}';
  }

  /// Coordinate-free match of the last [update] while the next maneuver is
  /// close, for diagnostic builds: shows progress jumps, lag and late prompts.
  String? approachDiagnostics({double withinMeters = 80}) {
    final fix = _lastFix;
    if (fix == null || _index >= _maneuvers.length) return null;
    final target = _maneuvers[_index];
    final remaining = target.routeDistance - fix.measured;
    if (remaining > withinMeters || remaining < -30) return null;
    final predicted = fix.predicted;
    return 'measured ${fix.measured.round()} m, '
        'predicted ${predicted == null ? '-' : '${predicted.round()} m'}, '
        'from route ${fix.fromRoute.toStringAsFixed(1)} m'
        '${fix.ambiguous ? ', ambiguous' : ''}, '
        'next ${target.maneuver.type}/${target.maneuver.modifier ?? '-'} '
        'at ${target.routeDistance.round()} m'
        '${_nowSpoken ? ', now spoken' : ''}'
        '${_wrongDirection ? ', wrong direction' : ''}'
        '${_headingDiagnostics(fix.measured)}, ${_trust.diagnostics}';
  }

  /// Travel bearing against the route direction at [progress]: about 0 on
  /// route; steady 0 with a growing offset suggests lag or a parallel way.
  String _headingDiagnostics(double progress) {
    final route = _trackingRoute;
    final bearing = _travelBearing;
    if (route == null || bearing == null) return ', heading -';
    final routeBearing = const Distance().bearing(
      _pointAlongRoute(route.points, max(0, progress - 10)),
      _pointAlongRoute(route.points, progress + 10),
    );
    final difference = ((bearing - routeBearing + 540) % 360 - 180).round();
    return ', heading ${difference >= 0 ? '+' : ''}$difference deg';
  }

  /// Coordinate-free summary of a newly set route: how far its start lies
  /// from [position] and which maneuvers guidance will announce, with names.
  String routeDiagnostics(LatLng position) {
    final route = _route;
    if (route == null || route.points.length < 2) {
      return 'no voice guidance';
    }
    final start = const Distance(roundResult: false)
        .distance(position, route.points.first);
    final projection = _projectOntoRoute(route.points, position);
    final maneuvers = _maneuvers.map((target) {
      final maneuver = target.maneuver;
      final name = maneuver.roadName.isEmpty ? '' : ' "${maneuver.roadName}"';
      return '${maneuver.bigJunction != null ? 'junction ' : ''}'
          '${maneuver.type}/${maneuver.modifier ?? '-'} '
          'at ${target.routeDistance.round()} m$name';
    }).join('; ');
    return '${_routeLength(route.points).round()} m, '
        'start ${start.toStringAsFixed(1)} m away, '
        'position ${projection.distanceFromRoute.toStringAsFixed(1)} m '
        'from route at ${projection.distanceAlongRoute.round()} m, '
        'maneuvers: ${maneuvers.isEmpty ? 'none' : maneuvers}';
  }

  bool get finalDestinationReached => _finalDestinationReached;

  /// Null guidance is legitimate only on the final, correctly matched straight.
  /// A stale progress window or exhausted maneuvers away from the route is not.
  bool hasHealthyMapProgress(LatLng position) {
    if (_bigJunction.quiet) return true;
    if (_route == null || _finalDestinationReached || _wrongDirection)
      return false;
    final projection = _projectionAtCurrentProgress(position);
    if (projection.isAmbiguous ||
        projection.distanceFromRoute > maximumRouteDistanceMeters) return false;
    return _isOverlappingProgress(projection.distanceAlongRoute) ||
        (_index >= _maneuvers.length &&
            !_routeRecoveryPending &&
            projection.distanceAlongRoute >= _routeProgress - 5);
  }

  GuidanceRecoveryResult recoverGuidance(LatLng position,
      {required double horizontalAccuracyMeters,
      required bool english,
      double speedMetersPerSecond = 0}) {
    final reanchored =
        resumeAt(position, horizontalAccuracyMeters: horizontalAccuracyMeters);
    final recovered = display(position,
        english: english, speedMetersPerSecond: speedMetersPerSecond);
    return GuidanceRecoveryResult(recovered,
        requiresReroute: !reanchored ||
            recoverableGuidanceStall(recovered,
                    voiceGuidanceAvailable: _route != null,
                    healthyMapProgress: hasHealthyMapProgress(position)) !=
                null);
  }

  bool setRoute(
    CycleRoute? route, {
    List<String?> intermediateDestinationNames = const [],
    LatLng? initialPosition,
  }) {
    if (identical(route, _trackingRoute)) return false;
    _trackingRoute = route;
    _bigJunction.reset(route?.bigJunctions ?? const []);
    final guidanceRoute = route?.supportsVoiceGuidance == true ? route : null;
    _route = guidanceRoute;
    _index = 0;
    _approachSpoken = false;
    _nowSpoken = false;
    _straightReminderSpoken.clear();
    _spokenArrivals.clear();
    _offRouteUpdates = 0;
    _offRouteWarningSpoken = false;
    _arrivals = const [];
    _intermediateArrivalCount = 0;
    _routeProgress = 0;
    _initialRoutePositionPending = initialPosition != null;
    _lastGuidanceFixAt = null;
    _clearGpsRecovery();
    _overlappingRouteIntervals = const [];
    _overlappingRouteWarningSpoken = false;
    _finalDestinationReached = false;
    _routeRecoveryPending = false;
    _wrongDirection = false;
    _wrongDirectionCandidate = false;
    _wrongDirectionSpoken = false;
    _travelBearing = null;
    _remainingEstimate = null;
    if (route == null) {
      _trust.clear();
    } else {
      _trust.reset();
    }
    _intermediateDestinationNames =
        List<String?>.of(intermediateDestinationNames);
    if (guidanceRoute == null || guidanceRoute.points.length < 2) {
      _maneuvers = const [];
      return true;
    }
    if (intermediateDestinationNames.isNotEmpty) {
      _overlappingRouteIntervals =
          _repeatedRouteIntervals(guidanceRoute.points);
    }
    final projectedManeuvers = <_GuidanceManeuver>[];
    var previousManeuverDistance = 0.0;
    for (final maneuver in guidanceRoute.maneuvers) {
      final projection = _projectOntoRoute(
        guidanceRoute.points,
        maneuver.location,
        minimumDistanceAlongRoute: previousManeuverDistance,
      );
      previousManeuverDistance = projection.distanceAlongRoute;
      projectedManeuvers.add(
        _GuidanceManeuver(
          maneuver,
          projection.distanceAlongRoute,
        ),
      );
    }
    final routedManeuvers = projectedManeuvers
        .where((maneuver) => _isRelevant(maneuver.maneuver))
        .toList();
    bool coveredByJunction(_GuidanceManeuver target) {
      if (target.maneuver.bigJunction != null) return false;
      return guidanceRoute.bigJunctions.any((junction) {
        if (target.routeDistance >= junction.entryDistance - .5 &&
            target.routeDistance <= junction.exitDistance + .5) return true;
        final maneuver = target.maneuver;
        final gap = junction.entryDistance - target.routeDistance;
        final slightOffset = maneuver.type == 'turn' &&
            const {'slight left', 'slight right'}.contains(maneuver.modifier);
        final straightContinuation =
            maneuver.type == 'continue' && maneuver.modifier == 'straight';
        if (gap <= .5 ||
            gap > 30 ||
            maneuver.enteringWayType != null ||
            !(slightOffset || straightContinuation)) return false;
        // A kerb offset immediately before the reviewed boundary must not
        // queue ahead of the macro. Preserve real turns, forks, way changes
        // and approaches that do not resume the same direction.
        return _angleBetweenSegments(
              _pointAlongRoute(
                  guidanceRoute.points, max(0, target.routeDistance - 12)),
              _pointAlongRoute(guidanceRoute.points, target.routeDistance),
              _pointAlongRoute(
                  guidanceRoute.points, max(0, junction.entryDistance - 10)),
              _pointAlongRoute(guidanceRoute.points, junction.entryDistance),
            ) <=
            25;
      });
    }

    final sortedManeuvers = [
      ...routedManeuvers,
      ..._geometryTurns(guidanceRoute, routedManeuvers),
      for (final junction in guidanceRoute.bigJunctions)
        _GuidanceManeuver(
            RouteManeuver(
                location: junction.entry,
                type: 'big junction',
                modifier: junction.modifier,
                bigJunction: junction),
            junction.entryDistance),
    ].where((target) => !coveredByJunction(target)).toList()
      ..sort((a, b) => a.routeDistance.compareTo(b.routeDistance));
    _maneuvers = _withoutStraightOffsetPairs(
      guidanceRoute.points,
      sortedManeuvers,
    );
    final arrivals = projectedManeuvers
        .where((maneuver) => maneuver.maneuver.type == 'arrive')
        .toList();
    _intermediateArrivalCount = max(
      _intermediateDestinationNames.length,
      arrivals.length - 1,
    );
    final expectedArrivalCount = _intermediateArrivalCount + 1;
    if (arrivals.length < expectedArrivalCount) {
      // RadlNavi removes the final walking access from spoken maneuvers. In
      // that case its final `arrive` maneuver is missing and the old logic
      // mistook the last intermediate stop for the destination.
      final destination = guidanceRoute.destinationConnector.isNotEmpty
          ? guidanceRoute.destinationConnector.last
          : guidanceRoute.points.last;
      final projection = _projectOntoRoute(
        guidanceRoute.points,
        destination,
        minimumDistanceAlongRoute:
            arrivals.isEmpty ? 0 : arrivals.last.routeDistance,
      );
      arrivals.add(
        _GuidanceManeuver(
          RouteManeuver(location: destination, type: 'arrive'),
          projection.distanceAlongRoute,
        ),
      );
    }
    _arrivals = arrivals.take(expectedArrivalCount).toList(growable: false);
    if (initialPosition != null) _projectionAtCurrentProgress(initialPosition);
    return true;
  }

  void reset() {
    setRoute(null);
  }

  /// Previews the next two turns from the current position without consuming
  /// their normal approach/turn announcements.
  String? startPreview({required bool english, LatLng? position}) {
    if (_bigJunction.quiet || _finalDestinationReached) return null;
    var progress = _routeProgress;
    if (position != null) {
      final projection = _projectionAtCurrentProgress(position);
      if (projection.isAmbiguous ||
          projection.distanceFromRoute > maximumRouteDistanceMeters ||
          _isOverlappingProgress(projection.distanceAlongRoute)) return null;
      progress = max(progress, projection.distanceAlongRoute);
    }
    final upcoming = _maneuvers
        .skip(_index)
        .where((target) => target.routeDistance >= progress - 5)
        .toList();
    if (upcoming.isNotEmpty && upcoming.first.maneuver.bigJunction != null) {
      final first = upcoming.first;
      return _formatSpokenManeuver(first,
          english: english,
          distanceMeters:
              max(10, _roundedDistance(first.routeDistance - progress)));
    }
    final turns = upcoming
        .takeWhile((target) => target.maneuver.bigJunction == null)
        .where((target) => _isRealTurn(target.maneuver))
        .take(2)
        .toList();
    if (turns.isEmpty) return null;

    final first = turns.first;
    if (first.maneuver.bigJunction != null) return null;
    final action = _startPreviewAction(first.maneuver, english);
    final String preview;
    if (first.routeDistance - progress <= nowDistanceMeters) {
      preview = english ? '${_sentenceCase(action)} here' : 'Hier $action';
    } else {
      final distance = spokenDistance(
          _roundedDistance(first.routeDistance - progress),
          english: english);
      preview = english ? '$distance, $action' : '$distance $action';
    }
    if (turns.length == 1) return '$preview.';
    final second = _startPreviewAction(turns[1].maneuver, english);
    return '$preview, ${english ? 'then' : 'danach'} $second.';
  }

  static String _startPreviewAction(RouteManeuver maneuver, bool english) {
    final action = maneuver.type == 'continue' &&
            (maneuver.modifier == 'left' || maneuver.modifier == 'right')
        ? english
            ? 'keep ${maneuver.modifier}'
            : '${maneuver.modifier == 'left' ? 'links' : 'rechts'} weiterfahren'
        : _actionWithoutWayType(maneuver, english);
    final wayType = maneuver.wayType ?? maneuver.enteringWayType;
    final roadName = maneuver.roadName.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (wayType == RouteWayType.road && roadName.isNotEmpty) {
      return '$action ${_roadNamePreposition(roadName, english)} $roadName';
    }
    if (wayType == RouteWayType.cycleway) {
      return '$action ${english ? 'onto the cycle path' : 'auf Radweg'}';
    }
    return action;
  }

  void _clearGpsRecovery() {
    _gpsRecoveryUntil = null;
    _gpsRecoveryCandidateAt = null;
    _gpsRecoveryCandidate = null;
    _gpsRecoveryProgress = null;
  }

  /// Re-anchor only after a GPS gap and two accurate, unambiguous forward fixes.
  /// Normal progress matching and the conservative stall fallback stay intact.
  bool recoverAfterGpsGap(
    LatLng position, {
    required DateTime fixTime,
    required double horizontalAccuracyMeters,
    bool allowRecovery = true,
  }) {
    final previous = _lastGuidanceFixAt;
    if (previous != null && !fixTime.isAfter(previous)) return false;
    _lastGuidanceFixAt = fixTime;
    if (!allowRecovery ||
        _route == null ||
        _bigJunction.quiet ||
        _wrongDirection ||
        _finalDestinationReached) {
      _clearGpsRecovery();
      return false;
    }
    if (previous != null &&
        fixTime.difference(previous) >= const Duration(seconds: 15)) {
      _clearGpsRecovery();
      _gpsRecoveryUntil = fixTime.add(const Duration(seconds: 15));
    }
    final until = _gpsRecoveryUntil;
    if (until == null) return false;
    if (fixTime.isAfter(until)) {
      _clearGpsRecovery();
      return false;
    }
    final route = _route!;
    final local = _projectOntoRoute(route.points, position,
        minimumDistanceAlongRoute: _routeProgress,
        maximumDistanceAlongRoute: _routeProgress + _maximumProgressJumpMeters,
        preferEarlierWithinMeters: _projectionContinuityToleranceMeters);
    if (!local.isAmbiguous &&
        local.distanceFromRoute <= maximumRouteDistanceMeters) {
      _clearGpsRecovery();
      return false;
    }
    final global = _projectOntoRoute(route.points, position,
        preferEarlierWithinMeters: _projectionContinuityToleranceMeters,
        preferClosest: true);
    if (!horizontalAccuracyMeters.isFinite ||
        horizontalAccuracyMeters < 0 ||
        horizontalAccuracyMeters > 20 ||
        global.isAmbiguous ||
        global.distanceFromRoute > 10 ||
        global.distanceAlongRoute < _routeProgress ||
        _isOverlappingProgress(global.distanceAlongRoute)) {
      _gpsRecoveryCandidate = null;
      _gpsRecoveryCandidateAt = null;
      _gpsRecoveryProgress = null;
      return false;
    }
    final candidate = _gpsRecoveryCandidate;
    final candidateAt = _gpsRecoveryCandidateAt;
    if (candidate != null && candidateAt != null) {
      final seconds = fixTime.difference(candidateAt).inMilliseconds / 1000;
      final movement =
          const Distance().as(LengthUnit.Meter, candidate, position);
      final progress = global.distanceAlongRoute - _gpsRecoveryProgress!;
      final minimumMovement =
          (max(_gpsRecoveryAccuracy, horizontalAccuracyMeters) * 1.5)
              .clamp(8.0, 25.0);
      if (seconds >= 1 &&
          seconds <= 5 &&
          movement >= minimumMovement &&
          movement <= 12 * seconds + 10 &&
          progress >= minimumMovement &&
          progress <= movement * 1.5 + 10) {
        _clearGpsRecovery();
        return resumeAt(position,
            horizontalAccuracyMeters: horizontalAccuracyMeters);
      }
      // Accumulate short movements, but never confirm an old or reversed fix.
      if (seconds <= 5 && progress >= 0 && movement < minimumMovement)
        return false;
    }
    _gpsRecoveryCandidate = position;
    _gpsRecoveryCandidateAt = fixTime;
    _gpsRecoveryProgress = global.distanceAlongRoute;
    _gpsRecoveryAccuracy = horizontalAccuracyMeters;
    return false;
  }

  /// Restarts maneuver guidance at the rider's current place on the route.
  ///
  /// This is used after an off-route episode. A freshly reset guidance session
  /// normally only searches a short distance ahead of the route start, which
  /// cannot locate a rider who rejoins farther along a long route.
  bool resumeAt(
    LatLng position, {
    double horizontalAccuracyMeters = 0,
  }) {
    _remainingEstimate = null;
    final route = _route;
    if (route == null) return false;
    final projection = _projectOntoRoute(route.points, position);
    final accuracyAllowance = horizontalAccuracyMeters.isFinite
        ? horizontalAccuracyMeters.clamp(0, maximumRouteDistanceMeters)
        : 0;
    if (projection.distanceFromRoute >
        maximumRouteDistanceMeters + accuracyAllowance) {
      return false;
    }

    _routeProgress = projection.distanceAlongRoute;
    _index = 0;
    _approachSpoken = false;
    _nowSpoken = false;
    _offRouteUpdates = 0;
    _offRouteWarningSpoken = false;
    _routeRecoveryPending = false;
    _advancePastManeuvers(_routeProgress);
    return true;
  }

  VoiceGuidanceDisplay? display(
    LatLng position, {
    required bool english,
    double speedMetersPerSecond = 0,
  }) {
    final route = _route;
    if (route == null) {
      // Valid geometry is sufficient for map-only routes without voice hints.
      _remainingEstimate = null;
      if (_trackingRoute == null || _trackingRoute!.points.length < 2)
        return null;
      final projection = _projectionAtCurrentProgress(position);
      _remainingEstimate = _estimateRemaining(projection);
      if (projection.distanceFromRoute <= maximumRouteDistanceMeters) {
        _routeProgress = max(_routeProgress, projection.distanceAlongRoute);
      }
      return null;
    }
    if (_finalDestinationReached) {
      // Guidance arrival can precede the actual end (access or a closed loop).
      // Only latch a statistic that has also reached the matched route end.
      if (_remainingEstimate?.hundredsOfMeters != 0) {
        final projection = _projectionAtCurrentProgress(position);
        _remainingEstimate = _estimateRemaining(projection);
        if (projection.distanceFromRoute <= maximumRouteDistanceMeters) {
          _routeProgress = max(_routeProgress, projection.distanceAlongRoute);
        }
      }
      return VoiceGuidanceDisplay(
        text: english ? 'Destination reached' : 'Ziel erreicht',
        type: 'arrive',
        isFinalDestination: true,
      );
    }
    _remainingEstimate = null;
    if (_bigJunction.active case final junction?) {
      if (_junctionExitTarget(position) case final handover?) {
        // At the exit, show what follows it, as after confirmed exit. A
        // poor fix can confirm the exit only after the turn has been taken.
        final travelled = _predictedDistanceAlongRoute(
            handover.measured, speedMetersPerSecond);
        var index = handover.index;
        while (index < _maneuvers.length &&
            _maneuvers[index].routeDistance - travelled < -5) {
          index++;
        }
        // Nothing but the destination follows: as on any final straight.
        if (index >= _maneuvers.length) return null;
        final target = _maneuvers[index];
        if (target.maneuver.bigJunction == null) {
          return VoiceGuidanceDisplay(
            text: _formatDisplay(target.maneuver,
                english: english,
                remainingMeters: target.routeDistance - travelled),
            type: target.maneuver.type,
            modifier: target.maneuver.modifier,
          );
        }
      }
      return VoiceGuidanceDisplay(
          text: _bigJunction.checkpointDisplay(english) ??
              junction.displayAction(english),
          type: 'turn',
          modifier: _bigJunction.checkpointModifier ?? junction.modifier);
    }
    final projection = _projectionAtCurrentProgress(position);
    _remainingEstimate = _estimateRemaining(projection);
    if (projection.isAmbiguous &&
        !_isOverlappingProgress(projection.distanceAlongRoute)) {
      _recordAmbiguousProgress(projection);
      return VoiceGuidanceDisplay(
        text: english
            ? 'Position unclear - watch map'
            : 'Position unklar - Karte beachten',
        type: 'map',
        mapReason: VoiceGuidanceMapReason.ambiguousPosition,
      );
    }
    final arrivalIndex =
        _wrongDirection ? null : _arrivalIndexAt(position, projection);
    if (arrivalIndex != null) {
      final isFinalDestination = !_isIntermediateArrival(arrivalIndex);
      if (isFinalDestination) _finalDestinationReached = true;
      _routeProgress = max(
          _routeProgress,
          isFinalDestination
              ? projection.distanceAlongRoute
              : _progressAtIntermediateStop(position, _arrivals[arrivalIndex]));
      _routeRecoveryPending = false;
      return VoiceGuidanceDisplay(
        text: _arrivalDisplay(arrivalIndex, english),
        type: 'arrive',
        isFinalDestination: isFinalDestination,
      );
    }
    if (projection.distanceFromRoute > maximumRouteDistanceMeters) {
      return null;
    }

    if (_wrongDirection) {
      return VoiceGuidanceDisplay(
        text: _turnAroundMessage(english),
        type: 'turn',
        modifier: 'uturn',
      );
    }

    _routeProgress = max(_routeProgress, projection.distanceAlongRoute);
    if (_isOverlappingProgress(projection.distanceAlongRoute)) {
      _advancePastManeuvers(_routeProgress);
      if (_overlappingJunction(position) case final next?) {
        return VoiceGuidanceDisplay(
          text: _formatLinkedDisplay(next.target,
              english: english, remainingMeters: next.remaining),
          type: next.target.maneuver.type,
          modifier: next.target.maneuver.modifier,
        );
      }
      return VoiceGuidanceDisplay(
        text: english
            ? 'Outbound/return overlap - watch map'
            : 'Hin-/Rückweg gleich - Karte beachten',
        type: 'map',
        mapReason: VoiceGuidanceMapReason.overlappingRoute,
      );
    }
    final travelled = _predictedDistanceAlongRoute(
      projection.distanceAlongRoute,
      speedMetersPerSecond,
    );
    _advancePastManeuvers(travelled,
        measuredDistance: projection.distanceAlongRoute);
    if (_index >= _maneuvers.length) return null;

    final target = _maneuvers[_index];
    final remaining = target.routeDistance - travelled;
    if (remaining < -5) return null;
    return VoiceGuidanceDisplay(
      text: _formatLinkedDisplay(
        target,
        english: english,
        remainingMeters: remaining,
      ),
      type: target.maneuver.type,
      modifier: target.maneuver.modifier,
    );
  }

  NavigationRemaining? _estimateRemaining(_RouteProjection projection) {
    final route = _trackingRoute;
    if (route == null ||
        _wrongDirection ||
        projection.isAmbiguous ||
        projection.distanceFromRoute > maximumRouteDistanceMeters ||
        !projection.totalDistance.isFinite ||
        projection.totalDistance <= 0) return null;
    final remaining = projection.totalDistance - projection.distanceAlongRoute;
    return NavigationRemaining.estimate(
        route, remaining / projection.totalDistance,
        // A route endpoint is distinct from the final destination/access.
        destinationReached: remaining <= 1);
  }

  /// Announces the current maneuver after startup/recovery or on request.
  ///
  /// Used once when the initial 25 metre start gate opens. Automatic calls
  /// omit late approach prompts; an explicit [repeat] still provides a short
  /// instruction. The immediate turn remains available in both cases.
  ///
  /// [announceCloseTurn]: after a new route, a first turn 15-25 m ahead is
  /// announced at once (compact) instead of only by its immediate prompt.
  String? announceCurrentManeuver(
    LatLng position, {
    required bool english,
    double speedMetersPerSecond = 0,
    bool repeat = false,
    bool announceCloseTurn = false,
  }) {
    final route = _route;
    if (route == null || _finalDestinationReached || _bigJunction.quiet)
      return null;
    final projection = _projectionAtCurrentProgress(position);
    if (projection.isAmbiguous ||
        projection.distanceFromRoute > maximumRouteDistanceMeters ||
        _isOverlappingProgress(projection.distanceAlongRoute)) {
      return null;
    }

    if (_wrongDirection) {
      return _announceWrongDirection(english, repeat: repeat);
    }

    _routeProgress = max(_routeProgress, projection.distanceAlongRoute);
    final travelled = _timingDistance(
      projection.distanceAlongRoute,
      speedMetersPerSecond,
      additionalSeconds: speechLeadSeconds,
      maximumMeters: maximumSpeechLookAheadMeters,
    );
    _advancePastManeuvers(travelled,
        measuredDistance: projection.distanceAlongRoute);
    if (_index >= _maneuvers.length) return null;

    final target = _maneuvers[_index];
    final remaining = target.routeDistance - travelled;
    if (target.maneuver.bigJunction case final junction?) {
      final distance = junction.entryDistance - projection.distanceAlongRoute;
      // Start/reroute guidance may precede the regular 120/40 metre prompts.
      // Do not consume either threshold when announcing this distant target.
      if (distance > BigJunctionGuidance.firstAnnouncementDistanceMeters) {
        if (_approachSpoken && !repeat) return null;
        _approachSpoken = true;
        // An explicit current instruction also covers a due midpoint reminder.
        _straightReminder(travelled, target.routeDistance, 'maneuver:$_index',
            english: english, target: target);
        return _formatSpokenManeuver(target,
            english: english, distanceMeters: _roundedDistance(distance));
      }
      return _announceJunction(junction, distance,
          english: english, repeat: repeat);
    }
    if (!_turnStillAhead(
            remaining, target.routeDistance - projection.distanceAlongRoute) ||
        target.maneuver.type == 'arrive') return null;
    if (remaining <= nowDistanceMeters) {
      if (_nowSpoken && !repeat) return null;
      _nowSpoken = true;
      return _formatSpokenManeuver(target, english: english, now: true);
    }
    if (!repeat &&
        !announceCloseTurn &&
        remaining < minimumApproachDistanceMeters) return null;
    if (_approachSpoken && !repeat) return null;
    _approachSpoken = true;
    // Re-enabling voice at the midpoint already announces this maneuver.
    // Do not immediately replace that prompt with the halfway reminder.
    _straightReminder(
      travelled,
      target.routeDistance,
      'maneuver:$_index',
      english: english,
      target: target,
    );
    return _formatSpokenManeuver(
      target,
      english: english,
      distanceMeters: _roundedDistance(remaining),
      compact: remaining < minimumApproachDistanceMeters,
    );
  }

  String? update(
    LatLng position, {
    required bool english,
    double speedMetersPerSecond = 0,
  }) {
    _lastFix = null;
    final checkpoint = _bigJunction.takeCheckpointInstruction(english);
    if (checkpoint != null) return checkpoint;
    final route = _route;
    if (route == null) return null;
    if (_bigJunction.quiet) {
      return _junctionExitHandover(position,
          english: english, speedMetersPerSecond: speedMetersPerSecond);
    }
    if (_finalDestinationReached) {
      final finalIndex = _arrivals.length - 1;
      if (finalIndex >= 0 && _spokenArrivals.add(finalIndex)) {
        return _arrivalAnnouncement(finalIndex, english);
      }
      return null;
    }
    final projection = _projectionAtCurrentProgress(position);
    _lastFix = _FixDiagnostics(projection);
    if (projection.isAmbiguous &&
        !_isOverlappingProgress(projection.distanceAlongRoute)) {
      _recordAmbiguousProgress(projection);
      return null;
    }
    final arrivalIndex =
        _wrongDirection ? null : _arrivalIndexAt(position, projection);
    if (arrivalIndex != null && _spokenArrivals.add(arrivalIndex)) {
      if (!_isIntermediateArrival(arrivalIndex)) {
        _finalDestinationReached = true;
      }
      _routeProgress = max(
          _routeProgress,
          _isIntermediateArrival(arrivalIndex)
              ? _progressAtIntermediateStop(position, _arrivals[arrivalIndex])
              : projection.distanceAlongRoute);
      _routeRecoveryPending = false;
      return _arrivalAnnouncement(arrivalIndex, english);
    }
    if (projection.distanceFromRoute > maximumRouteDistanceMeters) {
      _offRouteUpdates++;
      if (announceOffRouteWarning &&
          !_offRouteWarningSpoken &&
          _offRouteUpdates >= offRouteUpdatesBeforeWarning) {
        _offRouteWarningSpoken = true;
        return english
            ? 'No directions. You may be off route or have no GPS signal.'
            : 'Keine Ansage. Route möglicherweise verlassen oder kein GPS-Signal.';
      }
      return null;
    }
    _offRouteUpdates = 0;
    _offRouteWarningSpoken = false;

    if (_wrongDirection) return _announceWrongDirection(english);

    _routeProgress = max(_routeProgress, projection.distanceAlongRoute);
    if (_isOverlappingProgress(projection.distanceAlongRoute)) {
      _advancePastManeuvers(_routeProgress);
      if (_overlappingRouteWarningSpoken) {
        // The general map warning comes first; a due junction prompt follows
        // on the next fix while its 120/40 metre window is still open.
        final next = _overlappingJunction(position);
        return next == null
            ? null
            : _announceJunction(
                next.target.maneuver.bigJunction!, next.remaining,
                english: english);
      }
      _overlappingRouteWarningSpoken = true;
      return english
          ? 'Outbound and return routes are the same here. Watch the map.'
          : 'Hin- und Rückweg sind hier gleich. Auf Karte achten.';
    }
    _overlappingRouteWarningSpoken = false;

    final travelled = _timingDistance(
      projection.distanceAlongRoute,
      speedMetersPerSecond,
      additionalSeconds: speechLeadSeconds,
      maximumMeters: maximumSpeechLookAheadMeters,
    );
    _lastFix = _FixDiagnostics(projection, predicted: travelled);
    _advancePastManeuvers(travelled,
        measuredDistance: projection.distanceAlongRoute);
    // Standing: drift is no travel, and a turn prompt while waiting at a
    // light confuses. A due prompt follows on the first moving fix.
    if (_trust.stationary) return null;
    // Rather nothing than wrong: reminders with a distance wait while recent
    // fixes lag; the approach ("Gleich ...") carries no distance and the
    // immediate turn prompt remains (field test 01.12.2026: 14 approach
    // prompts were late or missing while suppressed).
    final distancePromptsAllowed = !_trust.unreliable;
    String? reminder(double targetDistance, String key,
            {_GuidanceManeuver? target, int? arrivalIndex}) =>
        distancePromptsAllowed
            ? _straightReminder(travelled, targetDistance, key,
                english: english, target: target, arrivalIndex: arrivalIndex)
            : null;
    int? nextArrivalIndex;
    for (var index = 0; index < _arrivals.length; index++) {
      if (!_spokenArrivals.contains(index) &&
          _arrivals[index].routeDistance >= travelled) {
        nextArrivalIndex = index;
        break;
      }
    }
    if (nextArrivalIndex != null &&
        (_index >= _maneuvers.length ||
            _arrivals[nextArrivalIndex].routeDistance <
                _maneuvers[_index].routeDistance)) {
      return reminder(
        _arrivals[nextArrivalIndex].routeDistance,
        'arrival:$nextArrivalIndex',
        arrivalIndex: nextArrivalIndex,
      );
    }
    if (_index >= _maneuvers.length) return null;

    final target = _maneuvers[_index];
    final remaining = target.routeDistance - travelled;
    if (target.maneuver.bigJunction case final junction?) {
      return _announceJunction(
              junction, junction.entryDistance - projection.distanceAlongRoute,
              english: english) ??
          reminder(target.routeDistance, 'maneuver:$_index', target: target);
    }
    if (!_nowSpoken &&
        _turnStillAhead(
            remaining, target.routeDistance - projection.distanceAlongRoute) &&
        remaining <= nowDistanceMeters) {
      _nowSpoken = true;
      return _formatSpokenManeuver(
        target,
        english: english,
        now: true,
      );
    }
    if (!_approachSpoken &&
        target.maneuver.type != 'arrive' &&
        remaining > nowDistanceMeters &&
        remaining >= minimumApproachDistanceMeters &&
        remaining <= approachDistanceMeters) {
      _approachSpoken = true;
      return _formatSpokenManeuver(
        target,
        english: english,
        distanceMeters: _roundedDistance(remaining),
      );
    }
    return reminder(target.routeDistance, 'maneuver:$_index', target: target);
  }

  String? _straightReminder(
    double travelled,
    double targetDistance,
    String key, {
    required bool english,
    _GuidanceManeuver? target,
    int? arrivalIndex,
  }) {
    var previousDistance = 0.0;
    for (final maneuver in _maneuvers) {
      if (maneuver.routeDistance < targetDistance) {
        previousDistance = max(previousDistance, maneuver.routeDistance);
      }
    }
    for (final arrival in _arrivals) {
      if (arrival.routeDistance < targetDistance) {
        previousDistance = max(previousDistance, arrival.routeDistance);
      }
    }
    final sectionLength = targetDistance - previousDistance;
    final halfway = previousDistance + sectionLength / 2;
    final remaining = targetDistance - travelled;
    if (sectionLength <= 500 ||
        _straightReminderSpoken.contains(key) ||
        travelled < halfway ||
        travelled > halfway + _maximumProgressJumpMeters ||
        remaining <=
            (target?.maneuver.bigJunction == null
                ? approachDistanceMeters
                : BigJunctionGuidance.firstAnnouncementDistanceMeters)) {
      return null;
    }
    _straightReminderSpoken.add(key);
    final distance = _roundedDistance(remaining);
    if (arrivalIndex != null) {
      final destination = _isIntermediateArrival(arrivalIndex)
          ? (english ? 'an intermediate stop' : 'ein Zwischenziel')
          : (english ? 'your destination' : 'dein Ziel');
      final spoken = spokenDistance(distance, english: english);
      return english
          ? 'Continue straight. $spoken you will reach $destination.'
          : 'Weiter geradeaus. $spoken erreichst du $destination.';
    }
    final instruction = formatManeuver(
      target!.maneuver,
      english: english,
      distanceMeters: distance,
    );
    return english
        ? 'Continue straight. $instruction'
        : 'Weiter geradeaus. ${instruction[0]}${instruction.substring(1)}';
  }

  void _recordAmbiguousProgress(_RouteProjection projection) {
    // Keep the continuity-preserving earlier candidate authoritative while
    // suppressing directions. Otherwise every update can compare the same
    // route window forever and leave "Watch the map" stuck indefinitely.
    _routeProgress = max(_routeProgress, projection.distanceAlongRoute);
    _advancePastManeuvers(_routeProgress);
  }

  _RouteProjection _projectionAtCurrentProgress(LatLng position) {
    final route = _trackingRoute;
    if (route == null) {
      return const _RouteProjection(0, double.infinity);
    }
    if (_initialRoutePositionPending) {
      // Route calculation can finish after the rider has passed early turns.
      // Match once across the new route, but never guess between nearby legs.
      final initial = _projectOntoRoute(route.points, position,
          preferEarlierWithinMeters: _projectionContinuityToleranceMeters);
      if (initial.isAmbiguous ||
          initial.distanceFromRoute > maximumRouteDistanceMeters)
        return initial;
      _initialRoutePositionPending = false;
      _routeProgress = initial.distanceAlongRoute;
      while (_index < _maneuvers.length &&
          _maneuvers[_index].routeDistance < _routeProgress - 5) {
        _next();
      }
    }
    if (_wrongDirection) {
      return _projectOntoRoute(route.points, position,
          preferEarlierWithinMeters: _projectionContinuityToleranceMeters);
    }
    var projection = _projectOntoRoute(
      route.points,
      position,
      minimumDistanceAlongRoute: _routeProgress,
      maximumDistanceAlongRoute: _routeProgress + _maximumProgressJumpMeters,
      preferEarlierWithinMeters: _projectionContinuityToleranceMeters,
    );
    if (projection.distanceFromRoute > maximumRouteDistanceMeters) {
      _routeRecoveryPending = true;
      return projection;
    }
    if (!_routeRecoveryPending) return projection;

    // A short route departure can end before the rerouting timers have fired.
    // Re-anchor guidance here as part of every regular position update, so a
    // stale progress window cannot leave "Watch the map" active indefinitely.
    final recovered = _projectOntoRoute(route.points, position);
    if (recovered.distanceFromRoute > maximumRouteDistanceMeters) {
      return projection;
    }
    _routeRecoveryPending = false;
    _routeProgress = recovered.distanceAlongRoute;
    _index = 0;
    _approachSpoken = false;
    _nowSpoken = false;
    _offRouteUpdates = 0;
    _offRouteWarningSpoken = false;
    _advancePastManeuvers(_routeProgress);
    projection = _projectOntoRoute(
      route.points,
      position,
      minimumDistanceAlongRoute: _routeProgress,
      maximumDistanceAlongRoute: _routeProgress + _maximumProgressJumpMeters,
      preferEarlierWithinMeters: _projectionContinuityToleranceMeters,
    );
    return projection;
  }

  int? _arrivalIndexAt(LatLng position, _RouteProjection projection) {
    for (var index = 0; index < _arrivals.length; index++) {
      if (_spokenArrivals.contains(index)) continue;
      if (const Distance().as(
            LengthUnit.Meter,
            position,
            _arrivals[index].maneuver.location,
          ) <=
          arrivalDistanceMeters) {
        // Preserve arrival after a GPS gap that skipped the progress window.
        // A global match still rejects an earlier occurrence on a loop.
        if (!_isIntermediateArrival(index) &&
            projection.totalDistance - projection.distanceAlongRoute >
                arrivalDistanceMeters) {
          final arrivalProjection =
              _projectOntoRoute(_trackingRoute!.points, position);
          if (arrivalProjection.totalDistance -
                  arrivalProjection.distanceAlongRoute >
              arrivalDistanceMeters) return null;
        }
        if (_isIntermediateArrival(index) &&
            _arrivals[index].routeDistance -
                    _progressAtIntermediateStop(position, _arrivals[index]) >
                arrivalDistanceMeters) {
          return null;
        }
        return index;
      }
      // Intermediate destinations must be reached in their planned order.
      // Otherwise a destination near an outbound section could be mistaken
      // for reached before a preceding stop on an overlapping return section.
      return null;
    }
    return null;
  }

  /// Route progress of the rider at an intermediate stop, never beyond it.
  ///
  /// A stop at the end of a spur or hook can be within the straight-line
  /// radius while the rider still has to travel there along the route.
  /// Moving progress to the stop itself would put the actual position behind
  /// the matching window, so a street used several times would be matched to
  /// a later pass (including big junctions there). Without a reliable match,
  /// the stop's own route position is kept as before.
  double _progressAtIntermediateStop(LatLng position, _GuidanceManeuver stop) {
    final along = _projectOntoRoute(_trackingRoute!.points, position,
        minimumDistanceAlongRoute: _routeProgress,
        preferEarlierWithinMeters: _projectionContinuityToleranceMeters);
    return along.distanceFromRoute <= maximumRouteDistanceMeters
        ? min(stop.routeDistance, along.distanceAlongRoute)
        : stop.routeDistance;
  }

  bool _isIntermediateArrival(int index) => index < _intermediateArrivalCount;

  String? _intermediateName(int index) {
    if (index >= _intermediateDestinationNames.length) return null;
    // Imported places may still contain a full geocoder address hierarchy.
    // Speak the landmark/street, while retaining the full name in the planner.
    final fullName = _intermediateDestinationNames[index]?.trim();
    final coordinates = fullName != null &&
        RegExp(r'^\[?\s*[+-]?\d+(?:\.\d+)?\s*,\s*[+-]?\d+(?:\.\d+)?\s*\]?$')
            .hasMatch(fullName);
    final parts = fullName?.split(',').map((part) => part.trim()).toList();
    final houseNumberFirst = parts != null &&
        parts.length > 1 &&
        RegExp(r'^\d+[a-zA-Z]?$').hasMatch(parts.first);
    final name = coordinates
        ? fullName
        : houseNumberFirst
            ? '${parts[1]} ${parts.first}'
            : parts?.first;
    return name == null || name.isEmpty ? null : name;
  }

  String _arrivalDisplay(int index, bool english) {
    if (!_isIntermediateArrival(index)) {
      return english ? 'Destination reached' : 'Ziel erreicht';
    }
    final name = _intermediateName(index);
    if (english) {
      return name == null ? 'Intermediate destination reached' : name;
    }
    return name == null ? 'Zwischenziel erreicht' : name;
  }

  String _arrivalAnnouncement(int index, bool english) {
    if (!_isIntermediateArrival(index)) {
      return english
          ? 'You have reached your destination.'
          : 'Du hast das Ziel erreicht.';
    }
    final name = _intermediateName(index);
    final number = index + 1;
    if (english) {
      return name == null
          ? 'You have reached intermediate destination $number.'
          : 'You have reached intermediate destination $number, $name.';
    }
    return name == null
        ? 'Du hast das Zwischenziel $number erreicht.'
        : 'Du hast das Zwischenziel $number, $name, erreicht.';
  }

  String _formatSpokenManeuver(
    _GuidanceManeuver target, {
    required bool english,
    bool now = false,
    int? distanceMeters,
    bool compact = false,
  }) {
    final next = _index + 1 < _maneuvers.length ? _maneuvers[_index + 1] : null;
    final gap = next == null
        ? double.infinity
        : next.routeDistance - target.routeDistance;
    final linkedNext = target.maneuver.bigJunction == null &&
        gap > 0 &&
        gap <= linkedManeuverDistanceMeters + 0.01;
    final nextJunction = next?.maneuver.bigJunction;
    final closeNext = linkedNext &&
        nextJunction == null &&
        gap <= closeManeuverDistanceMeters + 0.01;
    final first = formatManeuver(
      target.maneuver,
      english: english,
      now: now,
      distanceMeters: distanceMeters,
      compact: compact || closeNext,
    );
    if (next == null) return first;
    if (now &&
        gap > 1000 &&
        target.maneuver.type != 'arrive' &&
        !_arrivals.any((arrival) =>
            arrival.routeDistance > target.routeDistance &&
            arrival.routeDistance <= next.routeDistance)) {
      final kilometers = (gap / 1000).toStringAsFixed(1);
      final distance = english ? kilometers : kilometers.replaceAll('.', ',');
      return english
          ? '${first.substring(0, first.length - 1)}, then continue straight for $distance kilometers.'
          : '${first.substring(0, first.length - 1)}, danach $distance Kilometer geradeaus weiterfahren.';
    }
    if (!linkedNext) return first;

    if (nextJunction != null) {
      // The combined sentence is an actual advance prompt. Consume its current
      // threshold so the next GPS fix does not interrupt it with the same text.
      _bigJunction.announce(
          nextJunction, nextJunction.entryDistance - _routeProgress,
          english: english);
    }
    // With some distance between the turns there is time for the road name.
    final nextAction =
        _followingAction(next.maneuver, english, speakRoadName: !closeNext);
    final connector = closeNext
        ? (english ? 'then immediately' : 'danach sofort')
        : (english ? 'then' : 'danach');
    return '${first.substring(0, first.length - 1)}, $connector $nextAction.';
  }

  void _next() {
    _index++;
    _approachSpoken = false;
    _nowSpoken = false;
  }

  static String _followingAction(RouteManeuver maneuver, bool english,
      {bool speakRoadName = false}) {
    final junction = maneuver.bigJunction;
    if (junction == null) {
      return _action(maneuver, english,
          speakRoadName: speakRoadName, compact: true);
    }
    final text = junction.action(english).replaceFirst(RegExp(r'[.!?]+$'), '');
    return text[0].toLowerCase() + text.substring(1);
  }

  /// The ordinary maneuver following [junction] within the linked distance
  /// of its reviewed exit boundary (not of its entry), as a connector phrase.
  String? _afterJunction(RouteBigJunction junction, bool english) {
    final index = _maneuvers.indexWhere(
        (target) => identical(target.maneuver.bigJunction, junction));
    if (index < 0 || index + 1 >= _maneuvers.length) return null;
    final next = _maneuvers[index + 1];
    final gap = next.routeDistance - junction.exitDistance;
    if (next.maneuver.bigJunction != null ||
        !_isRealTurn(next.maneuver) ||
        gap < 0 ||
        gap > linkedManeuverDistanceMeters + 0.01) return null;
    final connector = gap <= closeManeuverDistanceMeters + 0.01
        ? (english ? 'then immediately' : 'danach sofort')
        : (english ? 'then' : 'danach');
    return '$connector ${_followingAction(next.maneuver, english)}';
  }

  /// Big junction advance prompt, linked to a turn just beyond its exit. While
  /// the crossing is active, guidance is quiet; that turn otherwise comes as a
  /// surprise right after the macro.
  String? _announceJunction(RouteBigJunction junction, double remaining,
      {required bool english, bool repeat = false}) {
    final text = _bigJunction.announce(junction, remaining,
        english: english, repeat: repeat);
    final following = _afterJunction(junction, english);
    if (text == null || following == null) return text;
    return '${text.replaceFirst(RegExp(r'[.!?]+$'), '')}, $following.';
  }

  /// The ordinary maneuver after the active big junction, once the rider has
  /// reached its exit. Exit confirmation needs two fixes clearly outside the
  /// reviewed area (8-15 m), which lies beyond a turn close to the boundary.
  ({int index, double measured})? _junctionExitTarget(LatLng position) {
    final junction = _bigJunction.active;
    final route = _trackingRoute;
    if (junction == null ||
        route == null ||
        _route == null ||
        _wrongDirection ||
        _finalDestinationReached) return null;
    final projection = _projectOntoRoute(route.points, position,
        minimumDistanceAlongRoute: max(0, junction.entryDistance - 15),
        maximumDistanceAlongRoute: junction.exitDistance + 120);
    // Near the planned exit only: leaving by another arm must not trigger the
    // planned turn; that case stays with the wrong-exit check.
    if (projection.isAmbiguous ||
        projection.distanceFromRoute > 15 ||
        projection.distanceAlongRoute <
            junction.exitDistance - _junctionExitHandoverMeters ||
        const Distance().as(LengthUnit.Meter, position, junction.exit) > 25)
      return null;
    var index = _index;
    while (index < _maneuvers.length &&
        _maneuvers[index].routeDistance <= junction.exitDistance) {
      index++;
    }
    // Straight continuations keep the normal flow after confirmed exit.
    if (index >= _maneuvers.length ||
        _maneuvers[index].maneuver.bigJunction != null ||
        !_isRealTurn(_maneuvers[index].maneuver)) return null;
    return (index: index, measured: projection.distanceAlongRoute);
  }

  String? _junctionExitHandover(LatLng position,
      {required bool english, required double speedMetersPerSecond}) {
    final handover = _junctionExitTarget(position);
    if (handover == null) return null;
    final target = _maneuvers[handover.index];
    final remaining = target.routeDistance -
        _predictedDistanceAlongRoute(handover.measured, speedMetersPerSecond,
            additionalSeconds: speechLeadSeconds,
            maximumMeters: maximumSpeechLookAheadMeters);
    if (remaining < -5 || remaining > nowDistanceMeters) return null;
    while (_index < handover.index) {
      _next();
    }
    if (_nowSpoken) return null;
    _nowSpoken = true;
    // The linked macro prompt already served as this turn's approach.
    _approachSpoken = true;
    return _formatSpokenManeuver(target, english: english, now: true);
  }

  String _formatLinkedDisplay(_GuidanceManeuver target,
      {required bool english, required double remainingMeters}) {
    final first = _formatDisplay(target.maneuver,
        english: english, remainingMeters: remainingMeters);
    if (target.maneuver.bigJunction case final junction?) {
      final following = _afterJunction(junction, english);
      return following == null ? first : '$first, $following';
    }
    if (_index + 1 >= _maneuvers.length) return first;
    final next = _maneuvers[_index + 1];
    final gap = next.routeDistance - target.routeDistance;
    if (gap <= 0 || gap > linkedManeuverDistanceMeters + 0.01) return first;
    final immediately = next.maneuver.bigJunction == null &&
        gap <= closeManeuverDistanceMeters + 0.01;
    final connector = immediately
        ? (english ? 'then immediately' : 'danach sofort')
        : (english ? 'then' : 'danach');
    final following = next.maneuver.bigJunction?.displayAction(english) ??
        _followingAction(next.maneuver, english);
    return '$first, $connector $following';
  }

  void _advancePastManeuvers(double travelled, {double? measuredDistance}) {
    while (_index < _maneuvers.length) {
      final target = _maneuvers[_index];
      final next =
          _index + 1 < _maneuvers.length ? _maneuvers[_index + 1] : null;
      final gap = next == null
          ? double.infinity
          : next.routeDistance - target.routeDistance;
      // Once spoken, a closely followed ordinary turn can hand over after a
      // measured 5m pass. Prediction alone must never skip it before the turn.
      final passedLinkedTurn = _nowSpoken &&
          target.maneuver.bigJunction == null &&
          gap > 0 &&
          gap <= linkedManeuverDistanceMeters + 0.01 &&
          measuredDistance != null &&
          measuredDistance > target.routeDistance + 5;
      if (travelled <= target.routeDistance + 25 && !passedLinkedTurn) break;
      _next();
    }
  }

  double _predictedDistanceAlongRoute(
    double measuredDistance,
    double speedMetersPerSecond, {
    double additionalSeconds = 0,
    double? maximumMeters,
  }) {
    if (!speedMetersPerSecond.isFinite || speedMetersPerSecond <= 0) {
      return measuredDistance;
    }
    final lookAhead =
        (speedMetersPerSecond * (lookAheadSeconds + additionalSeconds)).clamp(
      0.0,
      maximumMeters ?? maximumLookAheadMeters,
    );
    return measuredDistance + lookAhead;
  }

  /// A change of direction, not a straight continuation, notification or
  /// way-type-only transition.
  static bool _isRealTurn(RouteManeuver maneuver) {
    if (maneuver.type == 'exit roundabout' ||
        maneuver.type == 'exit rotary' ||
        maneuver.type == 'notification') return false;
    return maneuver.type == 'roundabout' ||
        maneuver.type == 'rotary' ||
        maneuver.type == 'roundabout turn' ||
        const {
          'left',
          'right',
          'slight left',
          'slight right',
          'sharp left',
          'sharp right',
          'uturn',
        }.contains(maneuver.modifier);
  }

  static bool _isRelevant(RouteManeuver maneuver) =>
      maneuver.type != 'depart' &&
      maneuver.type != 'arrive' &&
      (maneuver.enteringWayType != null ||
          (maneuver.type != 'notification' &&
              !(maneuver.type == 'new name' &&
                  (maneuver.modifier == null ||
                      maneuver.modifier == 'straight'))));

  bool _isOverlappingProgress(double progress) =>
      _overlappingRouteIntervals.any((interval) => interval.contains(progress));

  /// The next big junction on an outbound/return overlap, when the current
  /// pass is certain. Backend occurrences differ by direction, so a confirmed
  /// travel bearing along the matched pass distinguishes outbound from return;
  /// a later pass in the same direction must not lie within the local window.
  /// Ordinary turns there remain map-only.
  ({_GuidanceManeuver target, double remaining})? _overlappingJunction(
      LatLng position) {
    final route = _route;
    final bearing = _travelBearing;
    if (route == null || bearing == null || _index >= _maneuvers.length) {
      return null;
    }
    final target = _maneuvers[_index];
    final junction = target.maneuver.bigJunction;
    if (junction == null || junction.contains(position)) return null;
    // Local to established progress. The start-up match across the whole
    // route stays ambiguous on an out-and-back route although progress
    // already follows the earlier pass.
    final local = _projectOntoRoute(route.points, position,
        minimumDistanceAlongRoute: _routeProgress,
        maximumDistanceAlongRoute: _routeProgress + _maximumProgressJumpMeters,
        preferEarlierWithinMeters: _projectionContinuityToleranceMeters);
    if (local.isAmbiguous ||
        local.distanceFromRoute > maximumRouteDistanceMeters) return null;
    final progress = local.distanceAlongRoute;
    final remaining = junction.entryDistance - progress;
    if (remaining < 0 ||
        remaining > BigJunctionGuidance.firstAnnouncementDistanceMeters) {
      return null;
    }
    final routeBearing = const Distance().bearing(
      _pointAlongRoute(route.points, max(0, progress - 10)),
      _pointAlongRoute(route.points, progress + 10),
    );
    if (((bearing - routeBearing + 540) % 360 - 180).abs() > 45) return null;
    return (target: target, remaining: remaining);
  }

  static List<_RouteInterval> _repeatedRouteIntervals(List<LatLng> points) {
    final repeatedKeys = repeatedRouteSegmentKeys(points);
    final intervals = <_RouteInterval>[];
    var distanceAlongRoute = 0.0;
    for (var index = 0; index < points.length - 1; index++) {
      final segmentLength = const Distance().as(
        LengthUnit.Meter,
        points[index],
        points[index + 1],
      );
      final key = routeSegmentKey(points[index], points[index + 1]);
      if (key != null && repeatedKeys.contains(key)) {
        intervals.add(
          _RouteInterval(
            distanceAlongRoute,
            distanceAlongRoute + segmentLength,
          ),
        );
      }
      distanceAlongRoute += segmentLength;
    }
    return intervals;
  }

  /// Removes only pairs of slight turns where the route continues in nearly
  /// the same direction. Routing services can otherwise describe a kerb-level
  /// offset of a cycle crossing as two turns instead of simply going straight.
  /// Longer jogs (Königsplatz 18 m, Balanstraße 21 m) move the rider to the
  /// other side of a junction and must be announced.
  static List<_GuidanceManeuver> _withoutStraightOffsetPairs(
    List<LatLng> route,
    List<_GuidanceManeuver> maneuvers,
  ) {
    const maximumGapMeters = 10.0;
    const sampleDistanceMeters = 12.0;
    const maximumHeadingChangeDegrees = 25.0;
    final result = <_GuidanceManeuver>[];

    for (var index = 0; index < maneuvers.length; index++) {
      final first = maneuvers[index];
      if (index + 1 >= maneuvers.length) {
        result.add(first);
        continue;
      }
      final second = maneuvers[index + 1];
      final gap = second.routeDistance - first.routeDistance;
      if (!_areOppositeSlightTurns(route, first, second) ||
          gap <= 0 ||
          gap > maximumGapMeters) {
        result.add(first);
        continue;
      }

      final before = _pointAlongRoute(
        route,
        max(0, first.routeDistance - sampleDistanceMeters),
      );
      final atFirst = _pointAlongRoute(route, first.routeDistance);
      final atSecond = _pointAlongRoute(route, second.routeDistance);
      final after = _pointAlongRoute(
        route,
        second.routeDistance + sampleDistanceMeters,
      );
      final headingChange = _angleBetweenSegments(
        before,
        atFirst,
        atSecond,
        after,
      );
      if (headingChange <= maximumHeadingChangeDegrees) {
        index++;
        continue;
      }
      result.add(first);
    }
    return result;
  }

  static bool _areOppositeSlightTurns(List<LatLng> route,
      _GuidanceManeuver firstTarget, _GuidanceManeuver secondTarget) {
    final first = firstTarget.maneuver;
    final second = secondTarget.maneuver;
    bool isLeft(RouteManeuver maneuver) =>
        maneuver.modifier == 'left' || maneuver.modifier == 'slight left';
    bool isRight(RouteManeuver maneuver) =>
        maneuver.modifier == 'right' || maneuver.modifier == 'slight right';
    return first.type == 'turn' &&
        second.type == 'turn' &&
        first.enteringWayType == null &&
        second.enteringWayType == null &&
        ((isLeft(first) && isRight(second)) ||
            (isRight(first) && isLeft(second))) &&
        _isShallowOffsetTurn(route, firstTarget) &&
        _isShallowOffsetTurn(route, secondTarget);
  }

  static LatLng _pointAlongRoute(List<LatLng> route, double targetDistance) {
    var travelled = 0.0;
    const distance = Distance();
    for (var index = 0; index < route.length - 1; index++) {
      final start = route[index];
      final end = route[index + 1];
      final segmentLength =
          distance.as(LengthUnit.Meter, start, end).toDouble();
      if (travelled + segmentLength >= targetDistance && segmentLength > 0) {
        final fraction =
            ((targetDistance - travelled) / segmentLength).clamp(0.0, 1.0);
        return LatLng(
          start.latitude + (end.latitude - start.latitude) * fraction,
          start.longitude + (end.longitude - start.longitude) * fraction,
        );
      }
      travelled += segmentLength;
    }
    return route.last;
  }

  static double _angleBetweenSegments(
    LatLng before,
    LatLng atFirst,
    LatLng atSecond,
    LatLng after,
  ) {
    final latitudeRadians = atFirst.latitude * pi / 180;
    final metersPerLon = 111320.0 * cos(latitudeRadians);
    const metersPerLat = 111320.0;
    final incomingX = (atFirst.longitude - before.longitude) * metersPerLon;
    final incomingY = (atFirst.latitude - before.latitude) * metersPerLat;
    final outgoingX = (after.longitude - atSecond.longitude) * metersPerLon;
    final outgoingY = (after.latitude - atSecond.latitude) * metersPerLat;
    return (atan2(
              incomingX * outgoingY - incomingY * outgoingX,
              incomingX * outgoingX + incomingY * outgoingY,
            ) *
            180 /
            pi)
        .abs();
  }

  /// Geometry only identifies offset straight crossings for suppression. It
  /// must not soften a normal turn in spoken or displayed guidance.
  static bool _isShallowOffsetTurn(
      List<LatLng> route, _GuidanceManeuver target) {
    final maneuver = target.maneuver;
    if (maneuver.modifier == 'slight left' ||
        maneuver.modifier == 'slight right') return true;
    final routeDistance = target.routeDistance;
    if (routeDistance < 8) return false;
    final totalDistance = _routeLength(route);
    if (totalDistance - routeDistance < 8) return false;

    const sampleDistance = 12.0;
    final before = _pointAlongRoute(
      route,
      max(0, routeDistance - sampleDistance),
    );
    final at = _pointAlongRoute(route, routeDistance);
    final after = _pointAlongRoute(
      route,
      min(totalDistance, routeDistance + sampleDistance),
    );
    final turnDegrees = _angleBetweenSegments(before, at, at, after);
    return turnDegrees >= 15 && turnDegrees <= 50;
  }

  static double _routeLength(List<LatLng> route) {
    const distance = Distance();
    var result = 0.0;
    for (var index = 0; index < route.length - 1; index++) {
      result += distance
          .as(LengthUnit.Meter, route[index], route[index + 1])
          .toDouble();
    }
    return result;
  }

  /// Adds clear corners that routing services sometimes omit when the route
  /// follows the same named foot/cycle way through a junction.
  static List<_GuidanceManeuver> _geometryTurns(
    CycleRoute route,
    List<_GuidanceManeuver> routedManeuvers,
  ) {
    const minimumLegMeters = 7.0;
    const minimumTurnDegrees = 60.0;
    const maximumTurnDegrees = 135.0;
    const duplicateDistanceMeters = 25.0;
    final result = <_GuidanceManeuver>[];
    final maneuverDistances = route.maneuvers
        .map(
          (maneuver) => _projectOntoRoute(route.points, maneuver.location)
              .distanceAlongRoute,
        )
        .toList(growable: false);
    // A silent notification (mode change) must not hide a real corner (#338).
    final protectedDistances = [
      for (var i = 0; i < maneuverDistances.length; i++)
        if (route.maneuvers[i].type != 'notification' ||
            _isRelevant(route.maneuvers[i]))
          maneuverDistances[i]
    ];
    var routeDistance = 0.0;

    for (var index = 1; index < route.points.length - 1; index++) {
      final before = route.points[index - 1];
      final corner = route.points[index];
      final after = route.points[index + 1];
      final latitudeRadians = corner.latitude * pi / 180;
      final metersPerLon = 111320.0 * cos(latitudeRadians);
      const metersPerLat = 111320.0;
      final incomingX = (corner.longitude - before.longitude) * metersPerLon;
      final incomingY = (corner.latitude - before.latitude) * metersPerLat;
      final outgoingX = (after.longitude - corner.longitude) * metersPerLon;
      final outgoingY = (after.latitude - corner.latitude) * metersPerLat;
      final incomingLength =
          sqrt(incomingX * incomingX + incomingY * incomingY);
      final outgoingLength =
          sqrt(outgoingX * outgoingX + outgoingY * outgoingY);
      routeDistance += incomingLength;
      if (incomingLength < minimumLegMeters ||
          outgoingLength < minimumLegMeters) {
        continue;
      }

      final signedTurn = atan2(
            incomingX * outgoingY - incomingY * outgoingX,
            incomingX * outgoingX + incomingY * outgoingY,
          ) *
          180 /
          pi;
      final turnDegrees = signedTurn.abs();
      if (turnDegrees < minimumTurnDegrees ||
          turnDegrees > maximumTurnDegrees) {
        continue;
      }

      final isDuplicate = [...routedManeuvers, ...result].any(
            (maneuver) =>
                (maneuver.routeDistance - routeDistance).abs() <
                duplicateDistanceMeters,
          ) ||
          protectedDistances.any(
            (distance) =>
                (distance - routeDistance).abs() < duplicateDistanceMeters,
          );
      if (isDuplicate) continue;

      result.add(_GuidanceManeuver(
        RouteManeuver(
          location: corner,
          type: 'turn',
          modifier: signedTurn < 0 ? 'right' : 'left',
        ),
        routeDistance,
      ));
    }
    result.addAll(
        _roundedCurves(route, maneuverDistances, protectedDistances, result));
    return result;
  }

  /// Tight curves drawn with several points (#332, Richelstraße): no single
  /// point is a clear corner, and OSRM has no step without a routable branch.
  /// Wide road bends stay silent, the rider simply follows them.
  static List<_GuidanceManeuver> _roundedCurves(
    CycleRoute route,
    List<double> maneuverDistances,
    List<double> protectedDistances,
    List<_GuidanceManeuver> corners,
  ) {
    const maximumCurveMeters = 20.0;
    // A cycle path turning off at a junction bends more gently (#338,
    // Agnes-Bernauer-Straße), while a road like that is simply followed.
    const maximumCyclewayCurveMeters = 35.0;
    const legMeters = 10.0;
    const minimumTurnDegrees = 70.0;
    const maximumTurnDegrees = 135.0;
    const duplicateDistanceMeters = 25.0;
    final points = route.points;
    if (points.length < 4) return const [];

    // Metres on a local plane; whole-metre distances are too coarse here.
    final metersPerLon = 111320.0 * cos(points.first.latitude * pi / 180);
    final plane = [
      for (final point in points)
        Point<double>((point.longitude - points.first.longitude) * metersPerLon,
            (point.latitude - points.first.latitude) * 111320.0)
    ];
    final along = <double>[0];
    // Same measure as the other maneuvers, for the resulting distance.
    final routeDistances = <double>[0];
    for (var i = 1; i < points.length; i++) {
      along.add(along.last + plane[i].distanceTo(plane[i - 1]));
      routeDistances.add(routeDistances.last +
          const Distance().as(LengthUnit.Meter, points[i - 1], points[i]));
    }
    Point<double> at(double target) {
      var i = 1;
      while (i < plane.length - 1 && along[i] < target) i++;
      final length = along[i] - along[i - 1];
      final fraction = length == 0 ? 0.0 : (target - along[i - 1]) / length;
      return plane[i - 1] + (plane[i] - plane[i - 1]) * fraction;
    }

    // Inside a roundabout the bend belongs to the roundabout instruction.
    final roundabouts = <_RouteInterval>[
      for (var i = 0; i < route.maneuvers.length; i++)
        if (const {'roundabout', 'rotary'}.contains(route.maneuvers[i].type))
          _RouteInterval(
              maneuverDistances[i],
              i + 1 < maneuverDistances.length
                  ? maneuverDistances[i + 1]
                  : routeDistances.last)
    ];

    bool onCycleway(double distance) {
      final index =
          maneuverDistances.lastIndexWhere((start) => start <= distance);
      return index >= 0 &&
          route.maneuvers[index].wayType == RouteWayType.cycleway;
    }

    final result = <_GuidanceManeuver>[];
    // Tight curves first: they keep their exact start.
    for (final limit in const [
      maximumCurveMeters,
      maximumCyclewayCurveMeters
    ]) {
      var first = 1;
      while (first < points.length - 2) {
        int? curveEnd;
        var curveTurn = 0.0;
        if (along[first] >= legMeters &&
            (limit == maximumCurveMeters ||
                onCycleway(routeDistances[first]))) {
          final incoming = plane[first] - at(along[first] - legMeters);
          for (var last = first + 1;
              last < points.length - 1 &&
                  along[last] - along[first] <= limit &&
                  along.last - along[last] >= legMeters;
              last++) {
            final outgoing = at(along[last] + legMeters) - plane[last];
            final turn = atan2(
                  incoming.x * outgoing.y - incoming.y * outgoing.x,
                  incoming.x * outgoing.x + incoming.y * outgoing.y,
                ) *
                180 /
                pi;
            if (turn.abs() >= minimumTurnDegrees &&
                turn.abs() <= maximumTurnDegrees) {
              curveEnd = last;
              curveTurn = turn;
              break;
            }
          }
        }
        if (curveEnd == null) {
          first++;
          continue;
        }
        final start = routeDistances[first];
        final end = routeDistances[curveEnd];
        bool near(double distance) =>
            distance > start - duplicateDistanceMeters &&
            distance < end + duplicateDistanceMeters;
        if (!protectedDistances.any(near) &&
            ![...corners, ...result].any((c) => near(c.routeDistance)) &&
            !roundabouts.any((r) => r.contains(start))) {
          result.add(_GuidanceManeuver(
            RouteManeuver(
              location: points[first],
              type: 'turn',
              modifier: curveTurn < 0 ? 'right' : 'left',
            ),
            start,
          ));
        }
        first = curveEnd + 1;
      }
    }
    return result;
  }

  static int _roundedDistance(double meters) =>
      max(10, (meters / 10).round() * 10);

  /// The spoken distance before an action, e.g. "In 150 Metern".
  ///
  /// Field test 01.12.2026: exact metres cannot be judged on a bike, and
  /// the GPS can be off by tens of metres. Below 100 m the prompt says
  /// "Gleich" ("Shortly"); farther distances are rounded to 50 m up to
  /// 300 m, to 100 m below 1 km, to half kilometres up to 5 km and to whole
  /// kilometres beyond. The display keeps the exact distance.
  static String spokenDistance(int meters, {required bool english}) {
    if (meters < 100) return english ? 'Shortly' : 'Gleich';
    if (meters < 300) {
      final rounded = (meters / 50).round() * 50;
      return english ? 'In $rounded meters' : 'In $rounded Metern';
    }
    if ((meters / 100).round() < 10) {
      final rounded = (meters / 100).round() * 100;
      return english ? 'In $rounded meters' : 'In $rounded Metern';
    }
    final halves =
        meters <= 5000 ? (meters / 500).round() : (meters / 1000).round() * 2;
    final whole = halves ~/ 2;
    final half = halves.isOdd;
    if (english) {
      if (halves == 2) return 'In one kilometer';
      if (halves == 3) return 'In one and a half kilometers';
      return 'In ${half ? '$whole.5' : '$whole'} kilometers';
    }
    if (halves == 2) return 'In einem Kilometer';
    if (halves == 3) return 'In anderthalb Kilometern';
    if (half) {
      const words = {2: 'zwei', 3: 'drei', 4: 'vier'};
      return 'In ${words[whole]}einhalb Kilometern';
    }
    return 'In $whole Kilometern';
  }

  static String formatManeuver(
    RouteManeuver maneuver, {
    required bool english,
    bool now = false,
    int? distanceMeters,
    bool compact = false,
  }) {
    if (maneuver.bigJunction case final junction?) {
      if (now) return '${junction.sentenceAction(english)}.';
      final distance = spokenDistance(distanceMeters ?? 0, english: english);
      return english
          ? '$distance, ${junction.action(true)}.'
          : '$distance ${junction.action(false)}.';
    }
    if (maneuver.type == 'arrive') {
      return english
          ? 'You have reached your destination.'
          : 'Du hast das Ziel erreicht.';
    }

    final action =
        _action(maneuver, english, speakRoadName: !compact, compact: compact);
    if (now) {
      return english ? '${_sentenceCase(action)} here.' : 'Hier $action.';
    }
    final distance = spokenDistance(distanceMeters ?? 0, english: english);
    return english ? '$distance, $action.' : '$distance $action.';
  }

  static String _formatDisplay(
    RouteManeuver maneuver, {
    required bool english,
    required double remainingMeters,
  }) {
    if (maneuver.bigJunction case final junction?) {
      final action = junction.displayAction(english);
      return remainingMeters <= 0
          ? action
          : '${_roundedDistance(remainingMeters)} m $action';
    }
    if (remainingMeters <= 15) {
      final action = _action(maneuver, english);
      return english ? '${_sentenceCase(action)} here' : 'Hier $action';
    }
    final action = _shortAction(maneuver, english);
    final distance = _roundedDistance(remainingMeters);
    return english ? 'In $distance m $action' : 'In $distance m $action';
  }

  static String _shortAction(RouteManeuver maneuver, bool english) {
    if (maneuver.type == 'roundabout' ||
        maneuver.type == 'rotary' ||
        maneuver.type == 'roundabout turn') {
      final exit = maneuver.exit;
      if (exit != null) {
        return english ? 'take exit $exit' : '${_germanOrdinal(exit)} Ausfahrt';
      }
      return english ? 'enter roundabout' : 'in den Kreisverkehr';
    }
    if (_isRoundaboutExit(maneuver)) {
      return english ? 'exit right' : 'rechts ausfahren';
    }
    return switch (maneuver.modifier) {
      'uturn' => english ? 'turn around' : 'wenden',
      'sharp right' => english ? 'sharp right' : 'scharf rechts',
      'slight right' => english ? 'keep right' : 'leicht rechts',
      'right' => english ? 'right' : 'rechts',
      'sharp left' => english ? 'sharp left' : 'scharf links',
      'slight left' => english ? 'keep left' : 'leicht links',
      'left' => english ? 'left' : 'links',
      _ => english ? 'continue straight' : 'geradeaus',
    };
  }

  static String _roadNamePreposition(String roadName, bool english) {
    if (english) return 'onto';
    return RegExp(r'(ring|platz|weg|brücke|damm)$', caseSensitive: false)
            .hasMatch(roadName.trim())
        ? 'auf'
        : 'in';
  }

  static String _action(RouteManeuver maneuver, bool english,
      {bool speakRoadName = false, bool compact = false}) {
    // Keep essential qualifiers, roundabout exits and road/cycleway changes.
    // Close sequences omit street names and shorten the German turn verbs.
    final action = compact &&
            !english &&
            !const {'roundabout', 'rotary', 'roundabout turn'}
                .contains(maneuver.type)
        ? _shortAction(maneuver, english)
        : _actionWithoutWayType(maneuver, english);
    final roadName = maneuver.roadName.trim().replaceAll(RegExp(r'\s+'), ' ');
    final wayType = maneuver.wayType ?? maneuver.enteringWayType;
    if (speakRoadName && wayType == RouteWayType.road && roadName.isNotEmpty) {
      return '$action, ${_roadNamePreposition(roadName, english)} $roadName';
    }
    return switch (maneuver.enteringWayType) {
      RouteWayType.cycleway =>
        '$action, ${english ? 'onto the cycle path' : 'auf Radweg'}',
      RouteWayType.road =>
        '$action, ${english ? 'onto the road' : 'auf Straße'}',
      null => action,
    };
  }

  static String _actionWithoutWayType(RouteManeuver maneuver, bool english) {
    if (maneuver.type == 'roundabout' ||
        maneuver.type == 'rotary' ||
        maneuver.type == 'roundabout turn') {
      final exit = maneuver.exit;
      if (exit != null) {
        return english
            ? 'take exit $exit at the roundabout'
            : 'im Kreisverkehr die ${_germanOrdinal(exit)} Ausfahrt nehmen';
      }
      return english ? 'enter the roundabout' : 'in den Kreisverkehr einfahren';
    }
    if (_isRoundaboutExit(maneuver)) {
      return english ? 'exit right' : 'rechts ausfahren';
    }

    final direction = switch (maneuver.modifier) {
      'uturn' => english ? 'turn around' : 'wenden',
      'sharp right' =>
        english ? 'turn sharply right' : 'scharf rechts abbiegen',
      'slight right' => english ? 'bear right' : 'leicht rechts halten',
      'right' => english ? 'turn right' : 'rechts abbiegen',
      'sharp left' => english ? 'turn sharply left' : 'scharf links abbiegen',
      'slight left' => english ? 'bear left' : 'leicht links halten',
      'left' => english ? 'turn left' : 'links abbiegen',
      _ => english ? 'continue straight' : 'geradeaus weiterfahren',
    };
    return direction;
  }

  /// OSRM's modifier at a roundabout exit is only the small bearing change at
  /// the exit node, often "straight". There is no straight-on in a roundabout:
  /// the exit number was given on entry and leaving is always to the right.
  static bool _isRoundaboutExit(RouteManeuver maneuver) =>
      maneuver.type == 'exit roundabout' || maneuver.type == 'exit rotary';

  static String _germanOrdinal(int value) => switch (value) {
        1 => 'erste',
        2 => 'zweite',
        3 => 'dritte',
        4 => 'vierte',
        5 => 'fünfte',
        6 => 'sechste',
        _ => '$value.',
      };

  static String _sentenceCase(String value) =>
      '${value[0].toUpperCase()}${value.substring(1)}';

  static _RouteProjection _projectOntoRoute(
    List<LatLng> route,
    LatLng point, {
    double minimumDistanceAlongRoute = 0,
    double maximumDistanceAlongRoute = double.infinity,
    double preferEarlierWithinMeters = 0,
    bool preferClosest = false,
    bool includeBearing = false,
  }) {
    var cumulative = 0.0;
    final candidates = <_RouteProjection>[];
    final latitudeRadians = point.latitude * pi / 180;
    final metersPerLon = 111320.0 * cos(latitudeRadians);
    const metersPerLat = 111320.0;

    for (var i = 0; i < route.length - 1; i++) {
      final a = route[i];
      final b = route[i + 1];
      final ax = (a.longitude - point.longitude) * metersPerLon;
      final ay = (a.latitude - point.latitude) * metersPerLat;
      final bx = (b.longitude - point.longitude) * metersPerLon;
      final by = (b.latitude - point.latitude) * metersPerLat;
      final dx = bx - ax;
      final dy = by - ay;
      final lengthSquared = dx * dx + dy * dy;
      final t = lengthSquared == 0
          ? 0.0
          : (-(ax * dx + ay * dy) / lengthSquared).clamp(0.0, 1.0);
      final px = ax + dx * t;
      final py = ay + dy * t;
      final distanceSquared = px * px + py * py;
      final segmentLength = sqrt(lengthSquared);
      final distanceAlong = cumulative + segmentLength * t;
      if (distanceAlong + 1 >= minimumDistanceAlongRoute &&
          distanceAlong - 1 <= maximumDistanceAlongRoute) {
        candidates.add(
          _RouteProjection(distanceAlong, sqrt(distanceSquared),
              bearing: includeBearing && segmentLength > 0
                  ? atan2(dx, dy) * 180 / pi
                  : double.nan),
        );
      }
      cumulative += segmentLength;
    }
    if (candidates.isEmpty) {
      return const _RouteProjection(0, double.infinity);
    }
    final closestDistance =
        candidates.map((candidate) => candidate.distanceFromRoute).reduce(min);
    final plausible = candidates
        .where(
          (candidate) =>
              candidate.distanceFromRoute <=
              closestDistance + preferEarlierWithinMeters,
        )
        .toList();
    final earliest = plausible.reduce((earlier, candidate) =>
        candidate.distanceAlongRoute < earlier.distanceAlongRoute
            ? candidate
            : earlier);
    final selected = preferClosest
        ? plausible.reduce((earlier, candidate) {
            // Progress matching prefers continuity, but direction must use the
            // closest leg at a corner. Otherwise returning to a missed turn can
            // compare travel on the outgoing leg with the incoming leg's bearing.
            // Ambiguity below still considers every plausible candidate.
            if (candidate.distanceFromRoute != earlier.distanceFromRoute) {
              return candidate.distanceFromRoute < earlier.distanceFromRoute
                  ? candidate
                  : earlier;
            }
            return candidate.distanceAlongRoute < earlier.distanceAlongRoute
                ? candidate
                : earlier;
          })
        : earliest;
    final isAmbiguous = preferEarlierWithinMeters > 0 &&
        plausible.any(
          (candidate) =>
              (candidate.distanceAlongRoute - earliest.distanceAlongRoute)
                  .abs() >=
              _ambiguousRouteSeparationMeters,
        );
    return _RouteProjection(
      selected.distanceAlongRoute,
      selected.distanceFromRoute,
      isAmbiguous: isAmbiguous,
      totalDistance: cumulative,
      bearing: selected.bearing,
    );
  }
}

class _FixDiagnostics {
  _FixDiagnostics(_RouteProjection projection, {this.predicted})
      : measured = projection.distanceAlongRoute,
        fromRoute = projection.distanceFromRoute,
        ambiguous = projection.isAmbiguous;

  final double measured;
  final double fromRoute;
  final bool ambiguous;
  final double? predicted;
}

class _GuidanceManeuver {
  const _GuidanceManeuver(this.maneuver, this.routeDistance);

  final RouteManeuver maneuver;
  final double routeDistance;
}

class _RouteProjection {
  const _RouteProjection(
    this.distanceAlongRoute,
    this.distanceFromRoute, {
    this.isAmbiguous = false,
    this.totalDistance = 0,
    this.bearing = double.nan,
  });

  final double distanceAlongRoute;
  final double distanceFromRoute;
  final bool isAmbiguous;
  final double totalDistance;
  final double bearing;
}

class _RouteInterval {
  const _RouteInterval(this.start, this.end);

  final double start;
  final double end;

  bool contains(double value) => value >= start - 1 && value <= end + 1;
}

class VoiceGuidanceDisplay {
  const VoiceGuidanceDisplay({
    required this.text,
    required this.type,
    this.modifier,
    this.isFinalDestination = false,
    this.mapReason,
  });

  final String text;
  final String type;
  final String? modifier;
  final bool isFinalDestination;
  final VoiceGuidanceMapReason? mapReason;

  @override
  bool operator ==(Object other) =>
      other is VoiceGuidanceDisplay &&
      text == other.text &&
      type == other.type &&
      modifier == other.modifier &&
      isFinalDestination == other.isFinalDestination &&
      mapReason == other.mapReason;

  @override
  int get hashCode =>
      Object.hash(text, type, modifier, isFinalDestination, mapReason);
}
