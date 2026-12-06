import 'package:latlong2/latlong.dart';
import 'big_junction.dart';

class CycleRoute {
  List<LatLng> points;
  double distance;
  double duration;
  List<RouteManeuver> maneuvers;
  bool supportsVoiceGuidance;
  List<LatLng> destinationConnector;
  final List<RouteDisplaySection> displaySections;
  final List<RouteBigJunction> bigJunctions;
  RouteComfort? comfort;
  final RouteAnalysisContext? analysisContext;
  final Map<String, dynamic>? transferResponse;

  /// Metrics up to [points.last], excluding a separately rendered final access.
  /// Null means the provider totals already describe the navigable geometry.
  final double? navigationDistance;
  final double? navigationDuration;

  CycleRoute(
    this.points,
    this.distance,
    this.duration, {
    this.maneuvers = const [],
    this.supportsVoiceGuidance = true,
    this.destinationConnector = const [],
    this.displaySections = const [],
    this.bigJunctions = const [],
    this.comfort,
    this.analysisContext,
    this.transferResponse,
    this.navigationDistance,
    this.navigationDuration,
  });
}

/// Exact node annotations of the returned route, preserving leg boundaries.
class RouteAnalysisContext {
  RouteAnalysisContext(
    List<List<int>> legNodeIds, {
    this.baseUrl,
    this.variant = 'standard',
    List<RouteAnalysisLeg> legs = const [],
  })  : legs = List.unmodifiable(legs),
        legNodeIds = List.unmodifiable(
          legNodeIds.map((nodes) => List<int>.unmodifiable(nodes)),
        );

  final List<List<int>> legNodeIds;
  final String? baseUrl;
  final String variant;
  final List<RouteAnalysisLeg> legs;
}

/// Immutable OSRM annotations, including snapped endpoints and partial edges.
class RouteAnalysisLeg {
  RouteAnalysisLeg(
      {required List<int> nodes,
      required List<double> distance,
      required this.start,
      required this.end})
      : nodes = List.unmodifiable(nodes),
        distance = List.unmodifiable(distance);
  final List<int> nodes;
  final List<double> distance;
  final LatLng start;
  final LatLng end;

  Map<String, Object> toJson() => {
        'nodes': nodes,
        'distance': distance,
        'start': [start.longitude, start.latitude],
        'end': [end.longitude, end.latitude],
      };
}

/// Radl-Komfort metadata calculated by the RadlNavi backend, or for BRouter
/// routes coarsely estimated in the app ([estimated], coarse_route_comfort.dart).
class RouteComfort {
  const RouteComfort({
    required this.index,
    required this.coverage,
    required this.sufficientCoverage,
    required this.distribution,
    this.estimated = false,
  });

  final int? index;
  final bool estimated;
  final int coverage;
  final bool sufficientCoverage;
  final RouteComfortDistribution distribution;
}

class RouteComfortDistribution {
  const RouteComfortDistribution({
    required this.black,
    required this.red,
    required this.yellow,
    required this.green,
    required this.unrated,
  });

  final int black;
  final int red;
  final int yellow;
  final int green;
  final int unrated;
}

enum RouteWayType { cycleway, road }

class RouteManeuver {
  const RouteManeuver({
    required this.location,
    required this.type,
    this.modifier,
    this.roadName = '',
    this.exit,
    this.enteringWayType,
    this.wayType,
    this.bigJunction,
  });

  final LatLng location;
  final String type;
  final String? modifier;
  final RouteBigJunction? bigJunction;
  final String roadName;
  final int? exit;

  /// Present only for a known road <-> cycleway transition at this maneuver.
  final RouteWayType? enteringWayType;

  /// Known outgoing cycling way, also when its type has not changed.
  /// Unknown classes and non-cycling steps deliberately remain null.
  final RouteWayType? wayType;
}

/// Optional rendering metadata. Navigation continues to use CycleRoute.points.
class RouteDisplaySection {
  RouteDisplaySection(List<LatLng> points, {required this.pushing})
      : points = List.unmodifiable(points);

  final List<LatLng> points;
  final bool pushing;
}
