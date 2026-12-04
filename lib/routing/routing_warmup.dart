/// When to wake the RadlNavi services (munichways-radlnavi #55).
///
/// They run on Cloud Run without a minimum instance and fall asleep without
/// requests, so the first route after a pause waited for their start. Warming
/// up at app start, after a longer time in the background and when the route
/// type changes lets them start while the rider is still entering the
/// destination. Never periodically: that would keep the services awake and
/// cost money.
class RoutingWarmup {
  RoutingWarmup(
    this._warmUp, {
    this.backgroundPause = const Duration(minutes: 10),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final void Function(String variant) _warmUp;
  final Duration backgroundPause;
  final DateTime Function() _now;

  bool _started = false;
  String? _lastVariant;
  DateTime? _backgroundSince;

  /// App start. [variant] is null while every route goes to BRouter.
  void start(String? variant) {
    if (_started) return;
    _started = true;
    _send(variant);
  }

  void background() => _backgroundSince ??= _now();

  /// Back in the foreground: wakes the services again after [backgroundPause].
  void resumed(String? variant) {
    final since = _backgroundSince;
    _backgroundSince = null;
    if (!_started || since == null) return;
    if (_now().difference(since) > backgroundPause) _send(variant);
  }

  /// The route type the next route will use may have changed.
  void variantChanged(String? variant) {
    if (!_started || variant == _lastVariant) return;
    _send(variant);
  }

  void _send(String? variant) {
    _lastVariant = variant;
    if (variant != null) _warmUp(variant);
  }
}
