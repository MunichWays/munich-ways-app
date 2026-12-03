/// Tells the rider once that turn prompts may come late while the position
/// stays poor (field test 02.12.2026): knowing it, the rider can watch for
/// the turn instead of relying on the prompt timing.
///
/// Prompt timing is deliberately not moved: the real position can be ahead
/// of or behind the reported one. Android's accuracy value alone is no
/// reliable signal (fixes reporting 4 m were 12+ m beside the route), so the
/// app's own checks decide: fixes beside the route, frozen or lagging
/// progress, jumps or an accuracy clearly worse than usual.
///
/// Only a lasting episode while riding counts; leaving the route has its own
/// messages, and drift while standing is no travel. At most one warning per
/// [cooldown], so a ride with the screen off gets about one per 10 minutes.
class GpsQualityWarning {
  GpsQualityWarning({
    this.poorFor = const Duration(seconds: 20),
    this.cooldown = const Duration(minutes: 5),
  });

  final Duration poorFor;
  final Duration cooldown;

  DateTime? _poorSince;
  DateTime? _lastWarning;

  /// Whether to warn now. Call once per fix during app navigation.
  bool update({
    required DateTime now,
    required bool poor,
    required bool riding,
    required bool offRoute,
  }) {
    if (!poor || offRoute) {
      _poorSince = null;
      return false;
    }
    // Standing pauses the episode without ending it.
    final since = _poorSince ??= now;
    if (!riding || now.difference(since) < poorFor) return false;
    final last = _lastWarning;
    if (last != null && now.difference(last) < cooldown) return false;
    _lastWarning = now;
    _poorSince = null;
    return true;
  }

  /// New navigation: forget the previous ride.
  void reset() {
    _poorSince = null;
    _lastWarning = null;
  }

  static String message({required bool english}) => english
      ? 'GPS position imprecise. Directions may come late.'
      : 'GPS-Position ungenau. Ansagen können verspätet kommen.';
}
