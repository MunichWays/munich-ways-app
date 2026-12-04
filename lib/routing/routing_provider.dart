import 'package:latlong2/latlong.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/routing/routing_preferences.dart';

/// The rider's travel direction at the start of an automatic recalculation,
/// sent to RadlNavi as the OSRM `bearings` entry of the first coordinate.
///
/// Only a hint (RadlNavi backend 2.5.0, munichways-radlnavi #51): RadlNavi
/// keeps the route without direction when it already leaves along it, and
/// answers as without `bearings` when no route in this direction fits.
/// Providers without support ignore it.
class RouteStartHeading {
  const RouteStartHeading._(this.degrees, this.toleranceDegrees);

  /// Normalizes [bearing] to whole degrees 0..359; null when not finite.
  static RouteStartHeading? fromBearing(double? bearing,
      {int toleranceDegrees = defaultToleranceDegrees}) {
    if (bearing == null || !bearing.isFinite) return null;
    return RouteStartHeading._(bearing.round() % 360, toleranceDegrees);
  }

  static const int defaultToleranceDegrees = 45;

  final int degrees;
  final int toleranceDegrees;

  /// The OSRM `bearings` value: the start entry, then one empty entry for
  /// every further coordinate, e.g. `270,45;` for start and destination.
  String bearingsFor(int coordinateCount) =>
      '$degrees,$toleranceDegrees${';' * (coordinateCount - 1)}';

  @override
  bool operator ==(Object other) =>
      other is RouteStartHeading &&
      other.degrees == degrees &&
      other.toleranceDegrees == toleranceDegrees;

  @override
  int get hashCode => Object.hash(degrees, toleranceDegrees);

  @override
  String toString() => '$degrees deg ±$toleranceDegrees';
}

abstract interface class RouteComfortProvider {
  Future<RouteComfort> analyzeComfort(RouteAnalysisContext context);
}

/// Direct routing uses the same route and navigation contract as standard.
abstract interface class DirectRoutingProvider {
  Future<CycleRoute> routeDirect(List<LatLng> coordinates,
      {RouteStartHeading? startHeading});
}

abstract interface class RoutingProvider {
  Future<CycleRoute> route(
    List<LatLng> coordinates, {
    BRouterProfile profile = BRouterProfile.trekking,
    RouteStartHeading? startHeading,
  });
}

/// Wakes sleeping routing services before the first route (RadlNavi backend
/// 2.7.0, munichways-radlnavi #55). Sends no coordinates.
abstract interface class RoutingWarmupProvider {
  /// Completes without error, also when the server lacks the endpoint.
  Future<void> warmUp(String variant);
}

/// Relaxed exploration keeps the standard route/navigation response contract.
abstract interface class DiscoveryRoutingProvider {
  Future<CycleRoute> routeDiscovery(List<LatLng> coordinates,
      {RouteStartHeading? startHeading});
}
