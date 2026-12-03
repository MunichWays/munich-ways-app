/// Turn guidance or a status message (off route, GPS, pause, energy saving).
enum NavigationSpeechKind { guidance, status }

/// Decides whether a prompt may interrupt the one in progress.
///
/// Newer turn guidance replaces older guidance, which is stale by then, and
/// interrupts status messages. A status message never cuts turn guidance
/// off: it waits until that has been spoken. Only the latest waiting status
/// message is kept.
class NavigationSpeechQueue {
  NavigationSpeechQueue({
    this.maximumGuidanceDuration = const Duration(seconds: 8),
  });

  /// Upper bound for one guidance prompt including audio setup, in case the
  /// platform never reports its completion.
  final Duration maximumGuidanceDuration;

  DateTime? _guidanceSince;
  String? _pendingStatus;

  String? get pendingStatus => _pendingStatus;

  /// Whether [text] may be spoken now. A status message during guidance is
  /// kept instead and returned by [finished].
  bool request(NavigationSpeechKind kind, String text, DateTime now) {
    if (kind == NavigationSpeechKind.guidance) {
      _guidanceSince = now;
      return true;
    }
    final since = _guidanceSince;
    if (since != null && now.difference(since) < maximumGuidanceDuration) {
      _pendingStatus = text;
      return false;
    }
    _guidanceSince = null;
    return true;
  }

  /// The current prompt has been spoken completely (or failed). Returns a
  /// waiting status message to speak now. A cancellation by a newer prompt
  /// is no completion: the waiting message follows that newer prompt.
  String? finished() {
    _guidanceSince = null;
    final pending = _pendingStatus;
    _pendingStatus = null;
    return pending;
  }

  /// Route change or navigation end: waiting messages are obsolete.
  void clear() {
    _guidanceSince = null;
    _pendingStatus = null;
  }
}
