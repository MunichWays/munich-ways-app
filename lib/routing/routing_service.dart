import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:munich_ways/common/logger_setup.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/routing/oberbayern_coverage.dart';
import 'package:munich_ways/routing/routing_preferences.dart';
import 'package:munich_ways/routing/routing_provider.dart';

class RoutingService {
  RoutingService({
    required this.radlNavi,
    required this.bRouter,
    required this.radlNaviCoverage,
    this.requestTimeout = const Duration(seconds: 20),
    this.directRequestTimeout = const Duration(seconds: 45),
    this.bRouterRequestTimeout = const Duration(seconds: 75),
    this.comfortRequestTimeout = const Duration(seconds: 60),
    this.urgentRequestTimeout = const Duration(seconds: 20),
    this.urgentDirectRequestTimeout = const Duration(seconds: 20),
    this.urgentBRouterRequestTimeout = const Duration(seconds: 20),
    this.longRouteRequestTimeout = const Duration(seconds: 60),
  });

  /// Straight-line length from which a route counts as long.
  static const double longRouteMeters = 100000;

  final RoutingProvider radlNavi;
  final RoutingProvider bRouter;
  final RoutingCoverage radlNaviCoverage;
  final Duration requestTimeout;
  // Optional direct work may need a cold start; standard keeps its own budget.
  final Duration directRequestTimeout;
  final Duration bRouterRequestTimeout;
  final Duration comfortRequestTimeout;

  /// Budgets for an automatic recalculation while riding off the route. The
  /// shown route stays usable meanwhile, and a failed attempt is retried, so a
  /// stalled server must not hold the rider for up to 95 s per attempt.
  ///
  /// Field test 02.12.2026: RadlNavi answered recalculations of a 12 km
  /// route in 10.6-13.2 s, just beyond the former 10 s. Each BRouter
  /// fallback lost the big-junction guidance and started 40 m behind the
  /// rider, so three recalculations in a row followed. 20 s, as for Direct
  /// and BRouter, is cheaper than such a fallback.
  final Duration urgentRequestTimeout;
  final Duration urgentDirectRequestTimeout;
  final Duration urgentBRouterRequestTimeout;

  /// RadlNavi budget for a long route that is not urgent. Across Bavaria
  /// (munichways-radlnavi #55) a first route of up to ~400 km may take ~40 s
  /// on a cold service; shorter routes keep the field-tested budgets.
  final Duration longRouteRequestTimeout;

  bool get supportsVariants => radlNavi is DirectRoutingProvider;
  bool get supportsDiscovery => radlNavi is DiscoveryRoutingProvider;

  /// Wakes RadlNavi for [variant] without waiting; never throws.
  void warmUp(String variant) {
    final provider = radlNavi;
    if (provider is! RoutingWarmupProvider) return;
    final warmup = provider as RoutingWarmupProvider;
    unawaited(warmup.warmUp(variant).catchError((Object error) {
      log.i('RadlNavi warmup $variant failed: ${error.runtimeType}');
    }));
  }

  bool canAnalyzeComfort(CycleRoute route) =>
      route.analysisContext != null && radlNavi is RouteComfortProvider;

  /// Optional metadata never participates in routing-provider fallback.
  Future<RouteComfort> analyzeComfort(CycleRoute route) {
    final provider = radlNavi is RouteComfortProvider
        ? radlNavi as RouteComfortProvider
        : null;
    final context = route.analysisContext;
    if (provider == null || context == null) {
      throw StateError('Route does not support comfort analysis');
    }
    return provider.analyzeComfort(context).timeout(comfortRequestTimeout);
  }

  Future<CycleRoute> route(
    List<LatLng> coordinates, {
    required RoutingMode mode,
    required BRouterProfile bRouterProfile,
    bool direct = false,
    bool discovery = false,
    bool urgent = false,
    RouteStartHeading? startHeading,
  }) async {
    final long = !urgent && isLongRoute(coordinates);
    final standardTimeout = urgent
        ? urgentRequestTimeout
        : long
            ? _longer(requestTimeout, longRouteRequestTimeout)
            : requestTimeout;
    final directTimeout = urgent
        ? urgentDirectRequestTimeout
        : long
            ? _longer(directRequestTimeout, longRouteRequestTimeout)
            : directRequestTimeout;
    final bRouterTimeout =
        urgent ? urgentBRouterRequestTimeout : bRouterRequestTimeout;
    Future<CycleRoute> withBRouter(BRouterProfile profile) =>
        _routeWithBRouter(coordinates, profile, bRouterTimeout);
    if (coordinates.length < 2) {
      throw ArgumentError.value(
        coordinates,
        'coordinates',
        'At least two coordinates are required.',
      );
    }

    // Migrate the persisted shortest preference as well as the trip choice.
    final useDirect = direct ||
        (mode == RoutingMode.bRouterEverywhere &&
            bRouterProfile == BRouterProfile.shortest);
    final fallbackProfile = useDirect
        ? BRouterProfile.fastBike
        : discovery
            ? BRouterProfile.trekking
            : bRouterProfile;
    if ((!useDirect && mode == RoutingMode.bRouterEverywhere) ||
        !await _allCoordinatesCovered(coordinates)) {
      return withBRouter(fallbackProfile);
    }

    final provider = radlNavi;
    if (useDirect && provider is! DirectRoutingProvider) {
      return withBRouter(fallbackProfile);
    }

    if (!useDirect && discovery && provider is! DiscoveryRoutingProvider) {
      return withBRouter(BRouterProfile.trekking);
    }

    try {
      if (useDirect) {
        return await (provider as DirectRoutingProvider)
            .routeDirect(coordinates, startHeading: startHeading)
            .timeout(directTimeout);
      }
      if (discovery) {
        return await (provider as DiscoveryRoutingProvider)
            .routeDiscovery(coordinates, startHeading: startHeading)
            .timeout(directTimeout);
      }
      return await provider
          .route(coordinates, startHeading: startHeading)
          .timeout(standardTimeout);
    } catch (error, stackTrace) {
      log.i(
        'RadlNavi routing unavailable; falling back to BRouter',
        error: error,
        stackTrace: stackTrace,
      );
      return withBRouter(fallbackProfile);
    }
  }

  /// Whether the straight-line length through all points exceeds
  /// [longRouteMeters].
  static bool isLongRoute(List<LatLng> coordinates) {
    const distance = Distance();
    var meters = 0.0;
    for (var i = 1; i < coordinates.length; i++) {
      meters += distance(coordinates[i - 1], coordinates[i]);
      if (meters > longRouteMeters) return true;
    }
    return false;
  }

  static Duration _longer(Duration a, Duration b) => a > b ? a : b;

  Future<bool> _allCoordinatesCovered(List<LatLng> coordinates) async {
    for (final coordinate in coordinates) {
      if (!await radlNaviCoverage.contains(coordinate)) return false;
    }
    return true;
  }

  Future<CycleRoute> _routeWithBRouter(
    List<LatLng> coordinates,
    BRouterProfile profile,
    Duration timeout,
  ) =>
      bRouter.route(coordinates, profile: profile).timeout(timeout);
}
