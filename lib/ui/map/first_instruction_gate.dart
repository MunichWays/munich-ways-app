/// What to do with the first instruction after an automatic recalculation.
enum FirstInstructionAction { announce, wait, skip }

typedef FirstInstructionDecision = ({
  FirstInstructionAction action,
  String? note,
});

/// After an automatic recalculation, the first instruction must fit the
/// rider's position and travel direction. Field test 30.11.2026: after a
/// wrong turn and under a bridge, the new route was announced at once,
/// although it did not fit where and in which direction the rider was going.
///
/// The gate holds the instruction while the position is inconsistent or the
/// confirmed travel direction does not follow the new route. A wrong
/// direction is announced at once (turn around), a close turn as soon as the
/// position is consistent. After [maximumWait] the instruction is dropped
/// unless only the direction is still unknown; the regular distance prompts
/// of the next turn take over. Without [start], every decision is announce.
class FirstInstructionGate {
  static const Duration maximumWait = Duration(seconds: 15);

  /// A turn this close must not wait for a confirmed direction.
  static const double closeTurnMeters = 60;

  /// Travel direction within this angle of the route counts as following it.
  static const double fittingDeviationDegrees = 60;

  DateTime? _since;
  String? _waitReason;

  bool get pending => _since != null;

  void start(DateTime now) {
    _since = now;
    _waitReason = null;
  }

  void clear() {
    _since = null;
    _waitReason = null;
  }

  /// [directionDeviation] is the confirmed travel direction against the
  /// route at the matched position in degrees, null while unknown.
  /// Notes are coordinate-free and only returned when the state changes.
  FirstInstructionDecision evaluate({
    required DateTime now,
    required bool positionConsistent,
    required bool stationary,
    required bool wrongDirection,
    required double? directionDeviation,
    required double? nextManeuverMeters,
  }) {
    final since = _since;
    if (since == null) {
      return (action: FirstInstructionAction.announce, note: null);
    }
    final waited = now.difference(since);
    final direction = directionDeviation == null
        ? 'direction -'
        : 'direction ${directionDeviation.round()} deg';
    final closeTurn =
        nextManeuverMeters != null && nextManeuverMeters < closeTurnMeters;

    String? reason;
    var directionUnknown = false;
    if (wrongDirection) {
      reason = null;
    } else if (!positionConsistent) {
      reason = 'position inconsistent';
    } else if (closeTurn || stationary) {
      reason = null;
    } else if (directionDeviation == null) {
      reason = 'direction unknown';
      directionUnknown = true;
    } else if (directionDeviation > fittingDeviationDegrees) {
      reason = 'direction ${directionDeviation.round()} deg off the route';
    }

    final after = waited > Duration.zero ? ' after ${waited.inSeconds} s' : '';
    if (reason == null) {
      clear();
      final why = wrongDirection
          ? 'wrong direction'
          : closeTurn
              ? 'close turn'
              : stationary
                  ? 'standing'
                  : direction;
      return (
        action: FirstInstructionAction.announce,
        note: 'spoken$after, $why',
      );
    }
    if (waited >= maximumWait) {
      clear();
      return directionUnknown
          ? (
              action: FirstInstructionAction.announce,
              note: 'spoken$after, direction still unknown',
            )
          : (
              action: FirstInstructionAction.skip,
              note: 'skipped$after, $reason',
            );
    }
    if (reason == _waitReason) {
      return (action: FirstInstructionAction.wait, note: null);
    }
    _waitReason = reason;
    return (action: FirstInstructionAction.wait, note: 'waits: $reason');
  }
}
