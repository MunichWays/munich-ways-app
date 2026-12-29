import 'dart:convert';

import 'package:google_polyline_algorithm/google_polyline_algorithm.dart';
import 'package:http/http.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/common/json_body_extension.dart';
import 'package:munich_ways/common/logger_setup.dart';
import 'package:munich_ways/routing/routing_preferences.dart';
import 'package:munich_ways/routing/routing_provider.dart';

import '../model/route.dart';
import '../model/big_junction.dart';
import 'api_exception.dart';

// routing api based on munichways weights
// see https://github.com/MunichWays/munichways-radlnavi for the routing profile
// is based on https://github.com/Project-OSRM/osrm-backend, checkout their docs for api
class RadlNaviApi
    implements
        RoutingProvider,
        RouteComfortProvider,
        DirectRoutingProvider,
        DiscoveryRoutingProvider,
        RoutingWarmupProvider {
  Client? _client;
  final String baseUrl;
  final String variant;
  final bool bigJunctionGuidance;
  final _variantEndpoints = {
    'direct': _VariantEndpoint(),
    'discovery': _VariantEndpoint(),
  };

  static Uri _endpoint(String base, String path, [Map<String, String>? query]) {
    final uri = Uri.parse(base.contains('://') ? base : 'https://$base');
    if ((uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw ApiException('Invalid RadlNavi base URL');
    }
    final prefix = uri.path.replaceFirst(RegExp(r'/+$'), '');
    return uri.replace(path: '$prefix/$path', queryParameters: query);
  }

  Future<RadlNaviApi> _discoverVariant(String requested) async {
    final response = await _client!
        .get(_endpoint(baseUrl, 'routing_variants'))
        .timeout(const Duration(seconds: 3));
    if (response.statusCode != 200)
      throw ApiException('$requested routing unavailable');
    final capability = response.jsonBody()[requested];
    if (capability is! Map ||
        capability['available'] != true ||
        capability['base_url'] is! String) {
      throw ApiException('$requested routing unavailable');
    }
    final url = capability['base_url'] as String;
    _endpoint(
        url, 'route'); // Validate before caching, including local HTTP/port.
    return RadlNaviApi(
        baseUrl: url,
        variant: requested,
        client: _client,
        bigJunctionGuidance: bigJunctionGuidance);
  }

  // Optional metadata must never invalidate the standard route. Each variant
  // owns its cache/revision; late capability replies cannot replace new headers.
  void _rememberVariantEndpoints(Response response) {
    if (variant != 'standard') return;
    for (final entry in _variantEndpoints.entries) {
      final url = response.headers['x-${entry.key}-api-url'];
      if (url == null) continue;
      final state = entry.value;
      state.revision++;
      state.api = null;
      state.pending = null;
      try {
        if (url.trim().isEmpty) continue;
        _endpoint(url, 'route');
        state.api = RadlNaviApi(
            baseUrl: url,
            variant: entry.key,
            client: _client,
            bigJunctionGuidance: bigJunctionGuidance);
      } catch (_) {
        // Invalid optional metadata leaves capability discovery available.
      }
    }
  }

  Future<CycleRoute> _routeVariant(String requested, List<LatLng> coordinates,
      RouteStartHeading? startHeading) async {
    if (variant == requested) {
      return route(coordinates, startHeading: startHeading);
    }
    final state = _variantEndpoints[requested]!;
    if (state.api == null) {
      final revision = state.revision;
      final pending = state.pending ??= _discoverVariant(requested);
      try {
        final discovered = await pending;
        if (revision == state.revision) state.api ??= discovered;
      } catch (_) {
        if (revision == state.revision) {
          // Older/internal-only deployments still support Discovery through
          // the Standard gateway. Metadata failure must not remove that path.
          if (requested == 'discovery') {
            return RadlNaviApi(
                    baseUrl: baseUrl,
                    variant: requested,
                    client: _client,
                    bigJunctionGuidance: bigJunctionGuidance)
                .route(coordinates, startHeading: startHeading);
          }
          rethrow;
        }
      } finally {
        if (identical(state.pending, pending)) state.pending = null;
      }
      if (revision != state.revision)
        return _routeVariant(requested, coordinates, startHeading);
    }
    return state.api!.route(coordinates, startHeading: startHeading);
  }

  @override
  Future<CycleRoute> routeDirect(List<LatLng> coordinates,
          {RouteStartHeading? startHeading}) =>
      _routeVariant('direct', coordinates, startHeading);

  @override
  Future<CycleRoute> routeDiscovery(List<LatLng> coordinates,
          {RouteStartHeading? startHeading}) =>
      _routeVariant('discovery', coordinates, startHeading);

  /// Production API. Test builds may use the Bavaria test API with
  /// `--dart-define=RADLNAVI_API_URL=…`; release builds never set it.
  static const String RADLNAVI_URL = String.fromEnvironment('RADLNAVI_API_URL',
      defaultValue: "api.radlnavi.munichways.de");

  RadlNaviApi(
      {this.baseUrl = RADLNAVI_URL,
      this.variant = 'standard',
      this.bigJunctionGuidance = bigJunctionGuidanceEnabled,
      Client? client = null}) {
    if (client == null) {
      _client = Client();
    } else {
      _client = client;
    }
  }

  /// Generous on purpose: from backend 2.9.0 the server answers only once it
  /// is warm, 10-30 s for a cold service, and keeps the request open because
  /// Cloud Run throttles an instance without one. Nothing waits for it.
  static const warmUpTimeout = Duration(seconds: 60);

  /// `GET /warmup?variant=…` (backend 2.7.0, munichways-radlnavi #55): the
  /// server routes fixed short routes itself, so no coordinates leave the
  /// phone. Older backends answer 404; every answer and error is ignored,
  /// and nothing is retried.
  @override
  Future<void> warmUp(String variant) async {
    try {
      final response = await _client!
          .get(_endpoint(baseUrl, 'warmup', {'variant': variant}), headers: {
        'User-Agent': 'com.munichways.app/flutter'
      }).timeout(warmUpTimeout);
      log.i('RadlNavi warmup $variant: HTTP ${response.statusCode}');
    } catch (error) {
      log.i('RadlNavi warmup $variant failed: ${error.runtimeType}');
    }
  }

  // https://github.com/Project-OSRM/osrm-backend/blob/master/docs/http.md#route-service
  @override
  Future<CycleRoute> route(
    List<LatLng> coordinates, {
    BRouterProfile profile = BRouterProfile.trekking,
    RouteStartHeading? startHeading,
  }) async {
    String coordinatesString = coordinates
        .map((e) => '${e.longitude.toString()},${e.latitude.toString()}')
        .join(';');

    final queryParameters = {
      'alternatives': 'false',
      'steps': 'true',
      // Preserve the exact route for optional, subsequent comfort analysis.
      'annotations': 'nodes,distance',
      'variant': variant,
      // GeoJSON preserves the backend coordinates without encoded-polyline
      // rounding, which otherwise becomes visible beside rating lines at high
      // navigation zoom levels.
      'geometries': 'geojson',
      'overview': 'full',
      'continue_straight': 'default',
      if (bigJunctionGuidance) 'junction_guidance': 'true',
      // Start a recalculation in the travel direction (backend 2.5.0, #51).
      if (startHeading != null && coordinates.length >= 2)
        'bearings': startHeading.bearingsFor(coordinates.length),
    };

    Uri uri =
        _endpoint(baseUrl, 'route/v1/bike/$coordinatesString', queryParameters);
    log.d(uri.toString());

    Response response = await _client!.get(uri, headers: {
      "Accept": "application/json",
      if (bigJunctionGuidance) "X-Junction-Guidance-Version": "3",
      "User-Agent": "com.munichways.app/flutter"
    });
    switch (response.statusCode) {
      case 200:
        var json = response.jsonBody();
        _rememberVariantEndpoints(response);
        return parseResponse(json, coordinates);
      default:
        throw ApiException("Error retrieving route: " + response.body);
    }
  }

  /// Shared pure parsing path for HTTP routing and imported snapshots.
  CycleRoute parseResponse(
      Map<String, dynamic> json, List<LatLng> coordinates) {
    final firstRoute =
        (json['routes'] as List?)?.firstOrNull as Map<String, dynamic>?;
    if (firstRoute == null) {
      throw ApiException('RadlNavi response contains no route');
    }
    final points = _parseGeometry(firstRoute['geometry']);
    var distance = firstRoute['distance'] as num;
    var duration = firstRoute['duration'] as num;
    final maneuvers = <RouteManeuver>[];
    final steps = <Map<String, dynamic>>[];
    for (final leg in firstRoute['legs'] as List? ?? const []) {
      RouteWayType? previousWayType;
      Map<String, dynamic>? previousStep;
      for (final rawStep in leg['steps'] as List? ?? const []) {
        final step = rawStep as Map<String, dynamic>;
        steps.add(step);
        final intersections = step['intersections'];
        final outgoingWayType =
            intersections is List && intersections.isNotEmpty
                ? _intersectionWayType(intersections.first)
                : null;
        final pushingTurn = _pushingTurn(previousStep, step);
        final afterPushing =
            previousStep != null && _isUnriddenMode(previousStep['mode']);
        previousStep = step;
        final enteringWayType = outgoingWayType != null &&
                (previousWayType != null
                    ? previousWayType != outgoingWayType
                    : afterPushing && pushingTurn?.type == 'turn')
            ? outgoingWayType
            : null;
        // The last intersection describes the actual incoming road at the
        // NEXT maneuver. Unknown/ignored sections deliberately break the chain.
        previousWayType = step['mode'] == 'cycling' &&
                intersections is List &&
                intersections.isNotEmpty
            ? _intersectionWayType(intersections.last)
            : null;
        final maneuver = step['maneuver'] as Map<String, dynamic>? ?? const {};
        final location = maneuver['location'] as List?;
        if (location == null || location.length < 2) continue;
        maneuvers.add(RouteManeuver(
          location: LatLng(
            (location[1] as num).toDouble(),
            (location[0] as num).toDouble(),
          ),
          type: pushingTurn?.type ?? maneuver['type'] as String? ?? 'turn',
          modifier: pushingTurn?.modifier ?? maneuver['modifier'] as String?,
          roadName: step['name'] as String? ?? '',
          exit: (maneuver['exit'] as num?)?.toInt(),
          wayType: step['mode'] == 'cycling' ? outgoingWayType : null,
          enteringWayType: step['mode'] == 'cycling' &&
                  maneuver['type'] != 'depart' &&
                  maneuver['type'] != 'arrive'
              ? enteringWayType
              : null,
        ));
      }
    }

    final access = _splitDestinationAccess(
      points,
      steps,
      coordinates.last,
    );
    var spokenManeuvers = maneuvers;
    if (access.walkingStart != null) {
      // Search from the end: on a round trip the final walking access can
      // start exactly where an outbound maneuver lies.
      final firstWalkingManeuver = maneuvers.lastIndexWhere(
        (maneuver) =>
            maneuver.type != 'arrive' &&
            const Distance().as(
                  LengthUnit.Meter,
                  maneuver.location,
                  access.walkingStart!,
                ) <=
                1,
      );
      if (firstWalkingManeuver >= 0) {
        spokenManeuvers = maneuvers.sublist(0, firstWalkingManeuver);
      }
    }

    final displaySections = _displaySections(points, steps, access.route);
    final pushingSteps =
        steps.where((step) => _isUnriddenMode(step['mode'])).length;
    log.d('Route display: variant=$variant, steps=${steps.length}, '
        'pushingSteps=$pushingSteps, sections=${displaySections.length}');
    if (displaySections.isEmpty && pushingSteps > 0) {
      log.w('Pushing display unavailable: step geometry does not match route');
    }
    return CycleRoute(
      access.route,
      distance.toDouble(),
      duration.toDouble(),
      maneuvers: spokenManeuvers,
      bigJunctions: bigJunctionGuidance
          ? RouteBigJunction.parse(firstRoute['guidance'], access.route)
          : const [],
      transferResponse: {
        'code': 'Ok',
        'routes': [firstRoute],
        if (json['waypoints'] != null) 'waypoints': json['waypoints']
      },
      destinationConnector: access.connector,
      navigationDistance: _navigationMetric(
          distance.toDouble(), 'distance', points, steps, access),
      navigationDuration: _navigationMetric(
          duration.toDouble(), 'duration', points, steps, access),
      displaySections: displaySections,
      comfort: _parseComfort(firstRoute['comfort']),
      analysisContext:
          _parseAnalysisContext(firstRoute['legs'], json['waypoints']),
    );
  }

  /// The backend joins a pushing access (from a house or courtyard) to the
  /// ridden route and reports every joint as straight on, whatever its angle.
  /// The first turn onto the street was therefore never announced (#338).
  /// Null when the reported maneuver stands.
  ({String type, String modifier})? _pushingTurn(
      Map<String, dynamic>? previous, Map<String, dynamic> step) {
    final maneuver = step['maneuver'];
    if (previous == null ||
        maneuver is! Map ||
        maneuver['modifier'] != 'straight' ||
        !const {'notification', 'continue'}.contains(maneuver['type']) ||
        !(_isUnriddenMode(previous['mode']) || _isUnriddenMode(step['mode']))) {
      return null;
    }
    const straight = (type: 'notification', modifier: 'straight');
    final List<LatLng> before;
    final List<LatLng> after;
    try {
      before = _parseGeometry(previous['geometry']);
      after = _parseGeometry(step['geometry']);
    } catch (_) {
      // Step geometry is optional; the reported maneuver remains usable.
      return null;
    }
    if (before.isEmpty || after.isEmpty) return null;
    // Look a few metres back and ahead, past short kerb segments.
    LatLng? away(Iterable<LatLng> points) {
      final joint = points.first;
      LatLng? result;
      for (final point in points.skip(1)) {
        if (point == joint) continue;
        result = point;
        if (const Distance().as(LengthUnit.Meter, joint, point) >= 7) break;
      }
      return result;
    }

    final from = away(before.reversed);
    final to = away(after);
    if (from == null || to == null) return straight;
    final angle = (const Distance().bearing(after.first, to) -
                const Distance().bearing(from, before.last) +
                540) %
            360 -
        180;
    if (angle.abs() < 45) return straight;
    final side = angle > 0 ? 'right' : 'left';
    return (type: 'turn', modifier: angle.abs() > 135 ? 'sharp $side' : side);
  }

  static RouteWayType? _intersectionWayType(Object? intersection) {
    final classes = intersection is Map ? intersection['classes'] : null;
    if (classes is! List) return null;
    final cycleway = classes.contains('cycleway');
    final road = classes.contains('road');
    if (cycleway == road) return null;
    return cycleway ? RouteWayType.cycleway : RouteWayType.road;
  }

  RouteAnalysisContext? _parseAnalysisContext(
      Object? value, Object? waypoints) {
    if (value is! List ||
        value.isEmpty ||
        waypoints is! List ||
        waypoints.length != value.length + 1) return null;
    LatLng? endpoint(Object? waypoint) {
      final location = waypoint is Map ? waypoint['location'] : null;
      if (location is! List ||
          location.length != 2 ||
          location.any((v) => v is! num || !v.isFinite) ||
          (location[0] as num).abs() > 180 ||
          (location[1] as num).abs() > 90) return null;
      return LatLng(
          (location[1] as num).toDouble(), (location[0] as num).toDouble());
    }

    final legs = <RouteAnalysisLeg>[];
    for (var i = 0; i < value.length; i++) {
      final leg = value[i];
      final annotation = leg is Map ? leg['annotation'] : null;
      final nodes = annotation is Map ? annotation['nodes'] : null;
      final distances = annotation is Map ? annotation['distance'] : null;
      final start = endpoint(waypoints[i]);
      final end = endpoint(waypoints[i + 1]);
      // Broken optional metadata must never invalidate navigation.
      if (nodes is! List ||
          nodes.length < 2 ||
          nodes.any((id) => id is! int || id <= 0) ||
          distances is! List ||
          distances.length != nodes.length - 1 ||
          distances.any((d) => d is! num || !d.isFinite || d < 0) ||
          start == null ||
          end == null) return null;
      legs.add(RouteAnalysisLeg(
          nodes: nodes.cast<int>(),
          distance: distances.map((d) => (d as num).toDouble()).toList(),
          start: start,
          end: end));
    }
    return RouteAnalysisContext(legs.map((leg) => leg.nodes).toList(),
        legs: legs, baseUrl: baseUrl, variant: variant);
  }

  @override
  Future<RouteComfort> analyzeComfort(RouteAnalysisContext context) async {
    final nodeIds = <int>[];
    for (final nodes in context.legNodeIds) {
      // Match the existing backend's route_node_ids contract. Repeated visits
      // elsewhere in the route must remain in their original order.
      nodeIds.addAll(
          nodeIds.isNotEmpty && nodes.isNotEmpty && nodeIds.last == nodes.first
              ? nodes.skip(1)
              : nodes);
    }
    if (nodeIds.isEmpty) throw ApiException('Missing route analysis nodes');
    final response = await _client!.post(
      _endpoint(context.baseUrl ?? baseUrl, 'tag_distribution'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'User-Agent': 'com.munichways.app/flutter',
      },
      body: jsonEncode(context.legs.isEmpty
          ? {'node_ids': nodeIds, 'variant': context.variant}
          : {
              'legs': context.legs.map((leg) => leg.toJson()).toList(),
              'variant': context.variant
            }),
    );
    if (response.statusCode != 200) {
      throw ApiException('Could not retrieve route comfort');
    }
    final json = response.jsonBody();
    final comfort = _parseComfort(json['comfort']);
    if (json['ok'] != true || comfort == null) {
      throw ApiException('Invalid route comfort response');
    }
    return comfort;
  }

  RouteComfort? _parseComfort(Object? value) {
    if (value is! Map<String, dynamic>) return null;

    final index = _percentage(value['index'], nullable: true);
    final coverage = _percentage(value['coverage']);
    final sufficientCoverage = value['sufficientCoverage'];
    final rawDistribution = value['distribution'];
    if (coverage == null ||
        sufficientCoverage is! bool ||
        rawDistribution is! Map<String, dynamic>) {
      return null;
    }

    final black = _percentage(rawDistribution['black']);
    final red = _percentage(rawDistribution['red']);
    final yellow = _percentage(rawDistribution['yellow']);
    final green = _percentage(rawDistribution['green']);
    final unrated = _percentage(rawDistribution['unrated']);
    if (black == null ||
        red == null ||
        yellow == null ||
        green == null ||
        unrated == null ||
        black + red + yellow + green + unrated != 100 ||
        (sufficientCoverage && index == null)) {
      return null;
    }

    return RouteComfort(
      index: index,
      coverage: coverage,
      sufficientCoverage: sufficientCoverage,
      distribution: RouteComfortDistribution(
        black: black,
        red: red,
        yellow: yellow,
        green: green,
        unrated: unrated,
      ),
    );
  }

  int? _percentage(Object? value, {bool nullable = false}) {
    if (nullable && value == null) return null;
    if (value is! num || !value.isFinite) return null;
    final integer = value.toInt();
    if (value.toDouble() != integer || integer < 0 || integer > 100) {
      return null;
    }
    return integer;
  }

  List<LatLng> _parseGeometry(Object? geometry) {
    if (geometry is Map<String, dynamic>) {
      final coordinates = geometry['coordinates'];
      if (geometry['type'] != 'LineString' || coordinates is! List) {
        throw ApiException('Invalid RadlNavi GeoJSON geometry');
      }
      return coordinates.map((coordinate) {
        if (coordinate is! List || coordinate.length < 2) {
          throw ApiException('Invalid RadlNavi route coordinate');
        }
        return LatLng(
          (coordinate[1] as num).toDouble(),
          (coordinate[0] as num).toDouble(),
        );
      }).toList();
    }

    // Compatibility with older RadlNavi/OSRM deployments and recorded fixtures.
    if (geometry is String) {
      return decodePolyline(geometry)
          .map((coordinate) => LatLng(
                coordinate[0].toDouble(),
                coordinate[1].toDouble(),
              ))
          .toList();
    }
    throw ApiException('Missing RadlNavi route geometry');
  }

  List<RouteDisplaySection> _displaySections(
    List<LatLng> route,
    List<Map<String, dynamic>> steps,
    List<LatLng> navigableRoute,
  ) {
    // Match ordered step geometry, not nearest locations: loops and repeated
    // visits to a waypoint can have different modes on the same physical way.
    List<LatLng> withoutDuplicates(List<LatLng> points) {
      final result = <LatLng>[];
      for (final point in points) {
        if (result.isEmpty || result.last != point) result.add(point);
      }
      return result;
    }

    try {
      final points = withoutDuplicates(route);
      if (points.length < 2) return const [];
      final modes = <bool>[];
      var cursor = 0;
      for (final step in steps) {
        final maneuver = step['maneuver'] as Map<String, dynamic>?;
        if (maneuver?['type'] == 'arrive') continue;
        final geometry = withoutDuplicates(_parseGeometry(step['geometry']));
        if (geometry.isEmpty || geometry.first != points[cursor]) {
          return const [];
        }
        for (final point in geometry.skip(1)) {
          cursor++;
          if (cursor >= points.length || point != points[cursor]) {
            return const [];
          }
          modes.add(_isUnriddenMode(step['mode']));
        }
      }
      if (cursor != points.length - 1) return const [];
      // Final walking access is already rendered by destinationConnector.
      final limit = withoutDuplicates(navigableRoute).length - 1;
      final sections = <RouteDisplaySection>[];
      var first = 0;
      for (var edge = 0; edge < limit; edge++) {
        if (edge == limit - 1 || modes[edge] != modes[edge + 1]) {
          sections.add(RouteDisplaySection(points.sublist(first, edge + 2),
              pushing: modes[edge]));
          first = edge + 1;
        }
      }
      return List.unmodifiable(sections);
    } catch (_) {
      // Incomplete optional geometry must not break a usable navigation route.
      return const [];
    }
  }

  // Totals remain unchanged for planning. Navigation stops before final walking
  // access; use its step metrics, or a geometric proportion if those are absent.
  double? _navigationMetric(double total, String key, List<LatLng> points,
      List<Map<String, dynamic>> steps, _DestinationAccess access) {
    if (access.walkingStart == null || access.route.length == points.length) {
      return null;
    }
    var excluded = 0.0;
    var complete = true;
    for (final step in steps.reversed) {
      if ((step['maneuver'] as Map?)?['type'] == 'arrive') continue;
      if (!_isUnriddenMode(step['mode'])) break;
      final value = step[key];
      if (value is num && value.isFinite && value >= 0) {
        excluded += value;
      } else {
        complete = false;
      }
    }
    if (complete && excluded < total) return total - excluded;
    double length(List<LatLng> geometry) {
      var result = 0.0;
      for (var i = 1; i < geometry.length; i++) {
        result +=
            const Distance().as(LengthUnit.Meter, geometry[i - 1], geometry[i]);
      }
      return result;
    }

    final fullLength = length(points);
    return fullLength > 0 ? total * length(access.route) / fullLength : null;
  }

  _DestinationAccess _splitDestinationAccess(
    List<LatLng> route,
    List<Map<String, dynamic>> steps,
    LatLng destination,
  ) {
    LatLng? walkingStart;
    for (final step in steps.reversed) {
      final maneuver = step['maneuver'] as Map<String, dynamic>? ?? const {};
      if (maneuver['type'] == 'arrive') continue;
      if (!_isUnriddenMode(step['mode'])) break;
      final location = maneuver['location'] as List?;
      if (location != null && location.length >= 2) {
        walkingStart = LatLng(
          (location[1] as num).toDouble(),
          (location[0] as num).toDouble(),
        );
      }
    }

    var splitIndex = route.length - 1;
    if (walkingStart != null && route.length > 1) {
      var nearestDistance = double.infinity;
      for (var index = route.length - 1; index >= 1; index--) {
        final candidateDistance = const Distance().as(
          LengthUnit.Meter,
          route[index],
          walkingStart,
        );
        if (candidateDistance < nearestDistance) {
          nearestDistance = candidateDistance;
          splitIndex = index;
        }
      }
    }

    final solidRoute = route.sublist(0, splitIndex + 1);
    final connector =
        walkingStart == null ? <LatLng>[] : route.sublist(splitIndex).toList();
    final connectorStart = connector.isEmpty ? route.last : connector.last;
    if (const Distance().as(
          LengthUnit.Meter,
          connectorStart,
          destination,
        ) >
        1) {
      if (connector.isEmpty) connector.add(route.last);
      connector.add(destination);
    }
    return _DestinationAccess(solidRoute, connector, walkingStart);
  }

  static bool _isUnriddenMode(Object? mode) {
    final value = mode?.toString().toLowerCase() ?? '';
    return value == 'walking' ||
        value == 'pushing bike' ||
        value == 'pushing' ||
        value == 'inaccessible';
  }
}

class _DestinationAccess {
  const _DestinationAccess(this.route, this.connector, this.walkingStart);

  final List<LatLng> route;
  final List<LatLng> connector;
  final LatLng? walkingStart;
}

/// One authoritative resolution state for each independently deployed variant.
class _VariantEndpoint {
  RadlNaviApi? api;
  Future<RadlNaviApi>? pending;
  int revision = 0;
}
