import 'package:munich_ways/ui/street_details/street_details_sheet.dart';
import 'package:munich_ways/ui/street_details/rated_way_details_sheet.dart';
import 'package:munich_ways/model/rated_way.dart';
import 'package:munich_ways/model/geo_link.dart';
import 'package:munich_ways/model/gpx_import_exception.dart';
import 'package:munich_ways/api/route_transfer_io.dart';
import 'package:munich_ways/model/route_transfer.dart';
import 'package:munich_ways/ui/map/route_import_dialog.dart';
import 'package:munich_ways/ui/map/map_overlay/map_route_start_panel.dart';
import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' as latlong2;
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:munich_ways/api/recent_searches_store.dart';
import 'package:munich_ways/api/rating_tiles_version.dart';
import 'package:munich_ways/api/settings_store.dart';
import 'package:munich_ways/api/poi_geojson_repository.dart';
import 'package:munich_ways/common/asset_text.dart';
import 'package:munich_ways/common/logger_setup.dart';
import 'package:munich_ways/localization/app_localizations.dart';
import 'package:munich_ways/model/street_details.dart';
import 'package:munich_ways/model/place.dart';
import 'package:munich_ways/model/map_background.dart';
import 'package:munich_ways/model/poi_details.dart';
import 'package:munich_ways/model/example_places.dart';
import 'package:munich_ways/routing/oberbayern_coverage.dart';
import 'package:munich_ways/routing/radlnavi_region.dart';
import 'package:munich_ways/routing/routing_provider.dart';
import 'package:munich_ways/reviews/app_review_prompt_controller.dart';
import 'package:munich_ways/reviews/app_review_service.dart';
import 'package:munich_ways/ui/map/map_attribution.dart';
import 'package:munich_ways/ui/map/vector_basemap_constants.dart';
import 'package:munich_ways/ui/map/dark_map_style.dart';
import 'package:munich_ways/ui/map/aerial_map_style.dart';
import 'package:munich_ways/ui/map/cycling_rating_map_style.dart';
import 'package:munich_ways/ui/map/map_overlay/bikenet_selection_sheet.dart';
import 'package:munich_ways/ui/map/map_overlay_line_style.dart';
import 'package:munich_ways/screenshots/store_screenshot_config.dart';
import 'package:munich_ways/screenshots/store_screenshot_controls.dart';
import 'package:munich_ways/screenshots/store_screenshot_map_ready_semantics.dart';
import 'package:munich_ways/ui/map/map_route_state.dart';
import 'package:munich_ways/ui/map/map_overlay/map_bottom_action_buttons.dart';
import 'package:munich_ways/ui/map/map_overlay/map_home_destination_sheet.dart';
import 'package:munich_ways/ui/map/map_overlay/map_navigation_header_bar.dart';
import 'package:munich_ways/ui/map/map_overlay/map_overlay_button.dart';
import 'package:munich_ways/ui/map/map_overlay/map_route_comfort_summary.dart';
import 'package:munich_ways/ui/map/map_overlay/map_route_selection_panel.dart';
import 'package:munich_ways/ui/map/map_overlay/map_overlay_layout_constants.dart';
import 'package:munich_ways/ui/map/map_overlay/map_side_action_buttons.dart';
import 'package:munich_ways/ui/map/map_location_dialogs.dart';
import 'package:munich_ways/ui/map/ios_navigation_location_settings.dart';
import 'package:munich_ways/ui/map/navigation_audio.dart';
import 'package:munich_ways/ui/map/navigation_camera_follow.dart';
import 'package:munich_ways/ui/map/off_route_announcement.dart';
import 'package:munich_ways/ui/map/navigation_remaining.dart';
import 'package:munich_ways/ui/map/navigation_notification_permission.dart';
import 'package:munich_ways/ui/map/map_long_press_action_sheet.dart';
import 'package:munich_ways/ui/map/map_loading_overlay.dart';
import 'package:munich_ways/ui/map/map_screen_model.dart';
import 'package:munich_ways/ui/map/map_render_diagnostics.dart';
import 'package:munich_ways/ui/map/street_details_modal_listener.dart';
import 'package:munich_ways/ui/map/map_destination_offscreen_overlay.dart';
import 'package:munich_ways/ui/map/network_geojson.dart';
import 'package:munich_ways/ui/map/poi_geojson.dart';
import 'package:munich_ways/ui/map/example_places_map_style.dart';
import 'package:munich_ways/ui/map/route_position_snapper.dart';
import 'package:munich_ways/ui/map/route_overlap.dart';
import 'package:munich_ways/ui/map/route_display.dart';
import 'package:munich_ways/ui/map/route_planner_sheet.dart';
import 'package:munich_ways/ui/map/voice_guidance.dart';
import 'package:munich_ways/ui/info/info_sheet.dart';
import 'package:munich_ways/ui/poi_details/poi_details_sheet.dart';
import 'package:munich_ways/ui/app_theme_controller.dart';
import 'package:munich_ways/localization/app_locale_controller.dart';
import 'package:munich_ways/ui/energy_saving_controller.dart';
import 'package:munich_ways/ui/map/map_overlay/map_settings_sheet.dart';
import 'package:munich_ways/model/saved_route.dart';
import 'package:munich_ways/ui/theme.dart';
import 'package:munich_ways/ui/map/first_instruction_gate.dart';
import 'package:munich_ways/ui/map/gps_quality_warning.dart';
import 'package:munich_ways/ui/map/navigation_speech_queue.dart';
import 'package:munich_ways/ui/place_search/place_search_result.dart';
import 'package:munich_ways/ui/place_search/place_search_sheet.dart';
import 'package:provider/provider.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    this.startupInteractionsEnabled = true,
    this.createViewModel,
  });

  /// Map/style/ratings may load behind the first-run notice. Location prompts
  /// and startup messages wait until that notice is closed.
  final bool startupInteractionsEnabled;

  /// Inject dependencies without starting unrelated cache/network work in tests.
  /// The provider owns and disposes the supplied model, just as in the app.
  final MapScreenViewModel Function()? createViewModel;

  @override
  _MapScreenState createState() => _MapScreenState();
}

enum _RouteEndpointMove { start, destination }

@visibleForTesting
bool hasReliableMovementHeading({
  required double accuracy,
  required double heading,
  required double headingAccuracy,
  required double speed,
}) =>
    accuracy.isFinite &&
    accuracy <= 50 &&
    heading.isFinite &&
    heading >= 0 &&
    heading < 360 &&
    speed.isFinite &&
    speed >= 1 &&
    (heading != 0 || headingAccuracy > 0);

@visibleForTesting
bool isUsableMapPosition({
  required double latitude,
  required double longitude,
  required double accuracy,
}) =>
    latitude.isFinite &&
    latitude >= -90 &&
    latitude <= 90 &&
    longitude.isFinite &&
    longitude >= -180 &&
    longitude <= 180 &&
    accuracy.isFinite &&
    accuracy <= 1000;

@visibleForTesting
bool isFreshCachedPosition(DateTime timestamp, DateTime now) {
  final age = now.difference(timestamp);
  return !age.isNegative && age <= const Duration(minutes: 15);
}

@visibleForTesting
Duration trackingIntervalForEnergySaving(bool enabled) =>
    Duration(seconds: enabled ? 2 : 1);

@visibleForTesting
String energySavingAnnouncement(bool english) => english
    ? 'Energy saving mode enabled. Location updates are reduced.'
    : 'Energiesparmodus aktiviert. Standort wird seltener aktualisiert.';

/// A map gesture leaves the current perspective alone. Explicit north-up is
/// handled by its camera update; automatic following keeps the chosen tilt.
@visibleForTesting
double? navigationCameraTilt(MapScreenViewModel model) {
  if (!model.map3dEnabled ||
      (model.navigationStarted &&
          model.locationState == LocationState.NOT_AVAILABLE &&
          !model.canChangeMapBackground)) return 0;
  if (!model.navigationActive ||
      model.locationState != LocationState.FOLLOW_AND_ROTATE_MAP) {
    return model.mapInspectionTilt;
  }
  return model.navigationTilt;
}

@visibleForTesting
CameraPosition navigationCameraPosition(
  MapScreenViewModel model, {
  required LatLng target,
  required double zoom,
  required double bearing,
}) =>
    CameraPosition(
      target: target,
      zoom: zoom,
      bearing: bearing,
      tilt: navigationCameraTilt(model) ?? 0,
    );

/// Thins out faster deliveries while saving energy.
///
/// The platform already delivers about every 2 s in this mode. Arrival times
/// jitter, so the gate stays below that interval: a strict 2 s gate rejected
/// every fix arriving slightly early and halved the rate again to about 4 s.
@visibleForTesting
bool shouldAcceptTrackingUpdate({
  required bool energySaving,
  required DateTime? previousUpdate,
  required DateTime currentUpdate,
}) =>
    !energySaving ||
    previousUpdate == null ||
    currentUpdate.difference(previousUpdate) >=
        const Duration(milliseconds: 1500);

/// Native tilt values come back slightly off or clamped. Exact equality then
/// never matched, and a standing rider got a camera move on every fix.
@visibleForTesting
bool cameraTiltMatches(double? current, double target) =>
    current != null && (current - target).abs() < 0.1;

/// True when no fix arrived for [silence], measured from the last accepted
/// fix or, before the first one, from the start of the stream.
@visibleForTesting
bool isLocationStreamSilent({
  required DateTime? lastFix,
  required DateTime? streamStartedAt,
  required DateTime now,
  required Duration silence,
}) {
  final last = lastFix ?? streamStartedAt;
  return last == null || now.difference(last) >= silence;
}

/// Android only lets the app start its location foreground service while the
/// app is visible. Field test 03.12.2026 (#316): a restart decided on a short
/// screen-on ran once the screen was off again; geolocator_android then kept
/// the service marked as running although it never started, and with the
/// screen off every later navigation got no fixes until the app was killed.
@visibleForTesting
bool canStartLocationForegroundService({
  required TargetPlatform platform,
  required AppLifecycleState? lifecycle,
}) =>
    platform != TargetPlatform.android ||
    lifecycle == null ||
    lifecycle == AppLifecycleState.resumed;

enum LocationStreamAction {
  /// The running stream fits.
  keep,

  /// A restart would start the foreground service from the background: the
  /// running stream stays until the next return to the app.
  deferUntilVisible,

  /// Start without the background service: no navigation, or no stream is
  /// left and the service may not start now.
  startWithoutService,
  startWithService,
}

/// What [_MapScreenState._updateLocationStream] does with the location stream.
@visibleForTesting
LocationStreamAction locationStreamAction({
  required bool hasStream,
  required bool streamUsesService,
  required bool streamUsesEnergySaving,
  required bool serviceWanted,
  required bool energySaving,
  required bool restart,
  required bool serviceStartAllowed,
}) {
  if (hasStream &&
      !restart &&
      streamUsesService == serviceWanted &&
      streamUsesEnergySaving == energySaving) {
    return LocationStreamAction.keep;
  }
  if (!serviceWanted) return LocationStreamAction.startWithoutService;
  if (serviceStartAllowed) return LocationStreamAction.startWithService;
  return hasStream
      ? LocationStreamAction.deferUntilVisible
      : LocationStreamAction.startWithoutService;
}

@visibleForTesting
String offRouteSpokenMessage({
  required bool english,
  required bool automaticRerouting,
  required bool firstAnnouncement,
  bool missedTurn = false,
}) {
  final follows = firstAnnouncement && automaticRerouting;
  if (missedTurn) {
    if (english) {
      return follows ? 'Missed turn. Recalculation follows.' : 'Missed turn.';
    }
    return follows
        ? 'Abbiegung verpasst. Neuberechnung folgt.'
        : 'Abbiegung verpasst.';
  }
  if (english) {
    return follows ? 'Off route. Recalculation follows.' : 'Off route.';
  }
  return follows ? 'Route verlassen. Neuberechnung folgt.' : 'Route verlassen.';
}

/// Leaving the route at a turn is almost always a mistake: warn and
/// recalculate sooner so the rider can still turn back. Elsewhere, leaving
/// is often deliberate (another street, a short detour across a square), so
/// the longer delays avoid needless warnings and recalculations. Field test
/// 30.11.2026: 3 s / 8 s felt too hasty; 5 s / 12 s leave a little more
/// time to correct a wrong turn before the warning and the new route.
@visibleForTesting
({Duration announcement, Duration reroute}) offRouteTiming(
        {required bool missedTurn}) =>
    missedTurn
        ? (
            announcement: const Duration(seconds: 5),
            reroute: const Duration(seconds: 12)
          )
        : (
            announcement: const Duration(seconds: 10),
            reroute: const Duration(seconds: 20)
          );

/// The travel direction sent with an automatic recalculation, so the new
/// route starts the way the rider is going (munichways-radlnavi #51). Only
/// a fresh navigation fix as start with a moving, confirmed direction counts;
/// a direction after lost GPS needs a second agreeing movement first.
@visibleForTesting
RouteStartHeading? rerouteStartHeading(
        {required bool navigationFixStart,
        required bool directionConfirmed,
        required double? bearing}) =>
    navigationFixStart && directionConfirmed
        ? RouteStartHeading.fromBearing(bearing)
        : null;

/// Radius in pixels at zoom 0 of the light blue accuracy circle around the
/// location dot (512 px tiles); the layer doubles it per zoom level. The
/// radius is Android's horizontal accuracy, like other map apps show it.
/// Unknown or implausible values hide the circle (0); very large ones are
/// capped so a coarse first fix does not cover the whole map.
@visibleForTesting
double accuracyCircleRadiusAtZoom0(
    {required double accuracyMeters, required double latitude}) {
  if (!accuracyMeters.isFinite || accuracyMeters <= 0 || !latitude.isFinite) {
    return 0;
  }
  const earthCircumference = 40075016.686;
  final metersPerPixel =
      earthCircumference * cos(latitude * pi / 180).abs() / 512;
  if (metersPerPixel <= 0) return 0;
  return min(accuracyMeters, 200) / metersPerPixel;
}

/// The GPS warning fires only after 30 s without a usable fix. Off-route
/// detection needs such a fix, so this is a signal problem, not the route.
/// Recent but imprecise fixes are reported as such.
@visibleForTesting
String gpsSignalWarning(
    {required bool english, Duration? lastFixAge, double? lastFixAccuracy}) {
  final imprecise = lastFixAge != null &&
      lastFixAge <= const Duration(seconds: 5) &&
      lastFixAccuracy != null &&
      lastFixAccuracy > 50;
  if (english) {
    return imprecise
        ? 'GPS signal too imprecise. No directions.'
        : 'No GPS signal. No directions.';
  }
  return imprecise
      ? 'GPS-Signal zu ungenau. Keine Ansagen.'
      : 'Kein GPS-Signal. Keine Ansagen.';
}

class _MapScreenState extends State<MapScreen> with WidgetsBindingObserver {
  late final _appReviewPrompt = AppReviewPromptController(
    service: appReviewService,
    canPrompt: () =>
        mounted &&
        widget.startupInteractionsEnabled &&
        !kStoreScreenshots &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true &&
        MediaQuery.viewInsetsOf(context).bottom == 0 &&
        !mapViewModel.navigationStarted &&
        mapViewModel.destination == null &&
        !mapViewModel.loading &&
        !_nameNextMapSelection &&
        _pendingRouteMapSelection == null,
  );
  static const latlong2.LatLng _stachus = latlong2.LatLng(48.14, 11.5652);
  static const _voiceSignalWarningDelay = Duration(seconds: 30);
  static const _offRouteDisplayDelay = Duration(seconds: 2);
  // Off-route warning and recalculation delays: see offRouteTiming. Both
  // start with the same confirmed off-route episode; routing and TTS latency
  // are additional. A failed recalculation is retried after this delay.
  static const _automaticRerouteDelay = Duration(seconds: 20);
  static const _maximumConsecutiveReroutes = 3;
  static const _onRouteDistanceToResetReroutes = 100.0;
  static const _onRouteDurationToResetReroutes = Duration(seconds: 60);
  static const _minimumOnRouteDistanceForTimedReset = 30.0;
  static const _maximumOnRouteProgressStep = 200.0;
  static const _navigationStartZoom = 16.0;
  static const _offRouteZoom = 15.0;

  static const _kNetworkSourceId = 'munichways_radlnetz';
  static const _kRoutingCoverageSourceId = 'munichways_routing_coverage';
  static const _kRoutingCoverageLayerId = 'munichways_routing_coverage_outline';
  static const _kRoutingCoverageMaxZoom = 10.0;
  static const _kNetworkLayerVisibleGesamtId =
      'munichways_radlnetz_lines_gesamt';
  static const _kNetworkLayerDashedGesamtId =
      'munichways_radlnetz_lines_gesamt_dashed';
  static const _kNetworkLayerCasingGesamtId =
      'munichways_radlnetz_casing_gesamt';
  static const _kNetworkLayerVisibleRadlId = 'munichways_radlnetz_lines_radl';
  static const _kNetworkLayerDashedRadlId =
      'munichways_radlnetz_lines_radl_dashed';
  static const _kNetworkLayerCasingRadlId = 'munichways_radlnetz_casing_radl';
  static const _kNetworkLayerHitGesamtId = 'munichways_radlnetz_hit_gesamt';
  static const _kNetworkLayerHitRadlId = 'munichways_radlnetz_hit_radl';
  static const _kRadlVorrangMinZoom = 8.0;
  // Keep all ratings available in regional overviews without competing with
  // the priority cycling network at the widest zoom levels.
  static const _kGesamtnetzMinZoom = 10.0;
  static const _kCurrentLocationSourceId = 'munichways_current_location';
  static const _kCurrentLocationLayerId = 'munichways_current_location_dot';
  static const _kCurrentLocationAccuracyLayerId =
      'munichways_current_location_accuracy';
  static const _kDrinkingWaterSourceId = 'munichways_drinking_water';
  static const _kDrinkingWaterLayerId = 'munichways_drinking_water_symbols';
  static const _kDrinkingWaterImageId = 'munichways_drinking_water_icon';
  static const _kPublicToiletsSourceId = 'munichways_public_toilets';
  static const _kPublicToiletsLayerId = 'munichways_public_toilets_symbols';
  static const _kPublicToiletsImageId = 'munichways_public_toilets_icon';
  static const _kRepairStationsSourceId = 'munichways_repair_stations';
  static const _kRepairStationsLayerId = 'munichways_repair_stations_symbols';
  static const _kRepairStationsImageId = 'munichways_repair_stations_icon';
  static const _kExamplePlacesSourceId = 'munichways_example_places';
  static const _kExamplePlacesLayerId = 'munichways_example_places_symbols';
  static const _kExamplePlacesLabelLayerId = 'munichways_example_places_labels';
  static const _kExamplePlacesImageId = 'munichways_example_places_icon';

  /// Cycling route as GeoJSON (not [Line] annotation). Layer order: route, then
  /// Radl-Netz lines (gesamt, radl, hit), then basemap labels (water, streets, …)
  /// — all anchored with [kOpenFreeMapBasemapOverlayBelowLayerId] so the route never
  /// depends on network layer ids being present.
  static const _kRouteSourceId = 'munichways_route';
  static const _kRouteLayerId = 'munichways_route_line';
  static const _kRouteConnectorSourceId = 'munichways_route_connector';
  static const _kRouteConnectorLayerId = 'munichways_route_connector_line';
  static const _kRouteOverlapSourceId = 'munichways_route_overlap';
  static const _kRouteOverlapLayerId = 'munichways_route_overlap_arrows';
  static const _kRouteOverlapImageId = 'route-overlap-arrow-pair-v4';

  final GlobalKey<ScaffoldState> scaffoldKey = GlobalKey();
  final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey = GlobalKey();
  final GlobalKey _mapLibreViewKey = GlobalKey(debugLabel: 'maplibre_map');

  bool displayCurrentLocationOnResume = false;
  late MapScreenViewModel mapViewModel;

  MapLibreMapController? _mapController;
  bool _styleLoaded = false;
  bool _cameraReady = false;
  bool _cameraUpdateRunning = false;
  bool _firstCameraUpdate = true;
  CameraUpdate? _pendingCameraUpdate;
  bool _pendingCameraAnimated = true;
  bool _cameraPerspectiveSyncPending = false;
  // Perspective-only work waits for camera idle after an animation; normal
  // camera actions still run. Since maplibre_gl 0.28, animateCamera completes
  // on arrival on every platform (older iOS versions only acknowledged it).
  bool _cameraAnimationPending = false;
  bool _initialContentReady = false;
  bool _mapReadyNotified = false;
  bool _locationPrimeStarted = false;
  bool _overlaySyncScheduled = false;
  bool _overlaySyncRunning = false;
  bool _overlaySyncQueued = false;
  Timer? _overlaySyncRetryTimer;
  Timer? _cameraSaveTimer;
  int _overlaySyncRetryCount = 0;

  /// Line / GeoJSON feature id → street details (network taps + legacy line taps).
  final Map<String, StreetDetails> _streetDetailsByLineId = {};
  bool _networkGeoJsonReady = false;
  bool _routingCoverageGeoJsonReady = false;
  bool _routingCoverageLoadStarted = false;
  bool _routingCoverageSyncRunning = false;
  Map<String, dynamic>? _routingCoverageGeoJson;
  bool _routeGeoJsonReady = false;
  bool _currentLocationGeoJsonReady = false;
  bool _drinkingWaterGeoJsonReady = false;
  bool _drinkingWaterLoadStarted = false;
  bool _drinkingWaterSyncRunning = false;
  bool _drinkingWaterSyncQueued = false;
  Future<void> _poiStyleOperationTail = Future<void>.value();
  Map<String, dynamic>? _drinkingWaterGeoJson;
  Completer<Map<String, dynamic>> _firstDrinkingWaterData = Completer();
  final PoiGeoJsonRepository _poiGeoJsonRepository = PoiGeoJsonRepository();
  StreamSubscription<Map<String, dynamic>>? _drinkingWaterSubscription;
  StreamSubscription<Map<String, dynamic>>? _routingRegionSubscription;
  bool _publicToiletsGeoJsonReady = false;
  bool _publicToiletsLoadStarted = false;
  bool _publicToiletsSyncRunning = false;
  bool _publicToiletsSyncQueued = false;
  Map<String, dynamic>? _publicToiletsGeoJson;
  Completer<Map<String, dynamic>> _firstPublicToiletsData = Completer();
  StreamSubscription<Map<String, dynamic>>? _publicToiletsSubscription;
  bool _repairStationsGeoJsonReady = false;
  bool _secretTipsGeoJsonReady = false;
  bool _secretTipsSyncRunning = false;
  Map<String, dynamic>? _syncedSecretTips;
  static const _kSecretTipsSourceId = 'munichways_secret_tips';
  static const _kSecretTipsLayerId = 'munichways_secret_tips_symbols';
  static const _kSecretTipsImageId = 'munichways_secret_tips_icon';
  bool _examplePlacesGeoJsonReady = false;
  bool _examplePlacesSyncRunning = false;
  bool _repairStationsLoadStarted = false;
  bool _repairStationsSyncRunning = false;
  bool _repairStationsSyncQueued = false;
  Map<String, dynamic>? _repairStationsGeoJson;
  Completer<Map<String, dynamic>> _firstRepairStationsData = Completer();
  StreamSubscription<Map<String, dynamic>>? _repairStationsSubscription;
  final List<Symbol> _routePlanSymbols = [];
  latlong2.LatLng? _displayedRouteStartPoint;
  final Set<int> _routeWaypointImages = {};
  final Set<String> _routePointImages = {};
  StreamSubscription<Position>? _locationSubscription;
  bool _locationStreamUsesBackgroundNavigation = false;
  bool _locationStreamUsesEnergySaving = false;
  DateTime? _lastAcceptedLocationUpdate;
  DateTime? _locationStreamStartedAt;
  Timer? _locationWatchdog;
  int _locationStreamGeneration = 0;
  Position? _latestPosition;
  final OberbayernCoverage _nearbyPoiCoverage = OberbayernCoverage();
  bool _showNearbyPois = false;
  int _nearbyCoverageCheckGeneration = 0;
  Position? _pendingPosition;
  // The last fix evaluated for navigation, so rendering does not repeat it.
  Position? _lastNavigationFix;
  bool _locationRenderRunning = false;
  final _mapRenderDiagnostics = MapRenderDiagnostics();
  latlong2.LatLng? _lastLocationCameraPosition;
  double? _lastLocationCameraBearing;
  double? _smoothedMovementBearing;
  final NavigationMotionTracker _navigationMotion = NavigationMotionTracker();
  final NavigationCameraFollowGate _navigationCameraFollow =
      NavigationCameraFollowGate();
  bool _preserveNavigationZoom = false;
  bool _navigationTiltGesture = false;
  NavigationMotionSample _motionSample = const NavigationMotionSample();
  bool get _gpsStationary => !_navigationMotion.isMovingAt(DateTime.now());
  bool _movementHeadingAvailable = false;
  Timer? _movementHeadingFreshnessTimer;
  final FlutterTts _flutterTts = FlutterTts();
  int _speechRequestGeneration = 0;
  final NavigationSpeechQueue _speechQueue = NavigationSpeechQueue();
  final VoiceGuidance _voiceGuidance = VoiceGuidance(
    announceOffRouteWarning: false,
  );
  final NavigationStartGate _navigationStartGate = NavigationStartGate();
  final StalledGuidanceRecoveryGate _stalledGuidanceRecoveryGate =
      StalledGuidanceRecoveryGate();
  VoiceGuidanceStallReason? _activeGuidanceStallReason;
  VoiceGuidanceDisplay? _nextManeuver;
  final _navigationRemaining = NavigationRemainingController();
  double? _navigationPanelHeight;
  double _guidanceHeight = 0;
  EdgeInsets _navigationInsets = EdgeInsets.zero;
  EdgeInsets? _appliedNavigationInsets;
  VoiceGuidanceDisplay? _reroutingDisplay;
  RoutePlannerMapSelection? _pendingRouteMapSelection;
  _RouteEndpointMove? _pendingRouteEndpointMove;
  bool _nameNextMapSelection = false;
  Timer? _voiceSignalTimer;
  VoiceGuidanceDisplay? _gpsWarningDisplay;
  Timer? _offRouteDisplayTimer;
  final _offRouteAnnouncement = OffRouteAnnouncement();
  Timer? _automaticRerouteTimer;
  bool _offRouteEpisodeActive = false;
  bool _automaticRerouteCommitted = false;
  bool _automaticRerouteInFlight = false;
  int _automaticRerouteGeneration = 0;
  DateTime? _automaticRerouteRetryAt;
  bool _initialGuidanceAnnouncementPending = false;
  bool _closeTurnAnnouncementPending = false;
  final FirstInstructionGate _firstInstructionGate = FirstInstructionGate();
  final GpsQualityWarning _gpsQualityWarning = GpsQualityWarning();
  ({latlong2.LatLng position, DateTime time})? _previousGuidanceFix;
  bool _automaticReroutingSuspended = false;
  // Spoken once per pause; the map keeps showing it (#312).
  bool _reroutingPauseAnnounced = false;
  // "No reliable directions" with automatic rerouting off: once per route.
  bool _unreliableGuidanceAnnounced = false;
  // A due recalculation waits for a consistent position (underpass, #312).
  DateTime? _reroutePostponedSince;
  bool _reroutePostponementAnnounced = false;
  static const Duration _maximumReroutePostponement = Duration(seconds: 30);
  static const Duration _reroutePostponementAnnouncementDelay =
      Duration(seconds: 5);
  int _consecutiveAutomaticReroutes = 0;
  int _offRouteAnnouncementCount = 0;
  double _onRouteDistanceSinceReroute = 0;
  latlong2.LatLng? _lastOnRoutePosition;
  DateTime? _onRouteSinceReroute;
  final _notificationPermission = NavigationNotificationPermission();
  bool _mapAttributionExpanded = false;

  /// Map camera bearing (clockwise from north); [MapCompassControl] listens for
  /// visibility and [CompassButton] rotation. Updated in [MapLibreMap.onCameraMove].
  final ValueNotifier<double> _mapBearingDegrees = ValueNotifier<double>(0.0);

  /// Bumped on [MapLibreMap.onCameraIdle] so [MapCompassControl] can finish hide.
  final ValueNotifier<int> _compassIdleTick = ValueNotifier<int>(0);

  /// When these match the last sync, the corresponding map layers are skipped.
  int? _lastSyncedNetworkFingerprint;
  int? _lastRouteFingerprint;

  bool _storeScreenshotNetworkSynced = false;
  bool _storeScreenshotIdleCameraDone = false;
  bool _storeScreenshotIdleCameraScheduled = false;
  bool _initialRatingsRetryOffered = false;
  bool _storeScreenshotRouteVisualReady = false;

  /// Whether to embed [MapLibreMap]; false briefly on iOS only (see [initState]).
  late bool _mountMapView;
  String? _mapStyleString;
  bool? _darkMapStyle;
  MapBackground _mapBackground = MapBackground.cyclingRating;
  MapBackground _renderedMapBackground = MapBackground.cyclingRating;
  MapScreenViewModel? _observedMapModel;
  AppThemeController? _themeController;
  Future<void>? _mapStyleFuture;
  int _mapStyleRequest = 0;
  int _mapStyleGeneration = 0;
  bool _initialCameraLoaded = false;
  CameraPosition? _savedInitialCamera;
  bool _energySavingWasActive = false;

  StreetDetails? _streetDetailsForNetworkFeatureId(dynamic rawId) {
    if (rawId == null) return null;
    final id = rawId.toString();
    if (id.isEmpty) return null;
    return _streetDetailsByLineId[id];
  }

  StreamSubscription<Future<RouteTransfer>>? _transferSubscription;
  bool _transferDialogOpen = false;
  RouteTransfer? _deferredTransfer;
  StreamSubscription<GeoLink>? _destinationSubscription;
  GeoLink? _deferredDestination;
  int _destinationRequest = 0;

  /// Takes over an address or coordinates opened in another app (#337). The
  /// route is calculated and shown; navigation starts only by an explicit tap.
  Future<void> _receiveDestination(GeoLink link) async {
    if (!mounted) return;
    if (!widget.startupInteractionsEnabled) {
      _deferredDestination = link;
      return;
    }
    final request = ++_destinationRequest;
    final model = mapViewModel;
    if (link.isEmpty) {
      scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(
          content: Text(context.l10n.isEnglish
              ? 'The link contains no address.'
              : 'Der Link enthält keine Adresse.')));
      return;
    }
    // Close open sheets and dialogs, also those of a previous link.
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (model.navigationStarted && !await _confirmNewDestination(link)) return;
    if (!mounted || request != _destinationRequest) return;

    var place = link.place;
    if (place == null) {
      final latest = _latestPosition;
      final result = await showPlaceSearchSheet(
        context,
        initialQuery: link.query,
        searchCenter: link.near ??
            (latest == null
                ? null
                : latlong2.LatLng(latest.latitude, latest.longitude)),
        showRoutePlannerOption: false,
        enableSpeechInput: !model.navigationStarted,
      );
      if (!mounted || request != _destinationRequest) return;
      if (result == PlaceSearchSheetResult.selectOnMap) _promptMapSelection();
      if (result is! Place) return;
      place = result;
    }
    if (model.navigationStarted) _endRoute(model);
    // Its hint would otherwise stay on the map.
    if (_pendingRouteEndpointMove != null) {
      scaffoldMessengerKey.currentState?.hideCurrentSnackBar();
    }
    setState(() {
      _nameNextMapSelection = false;
      _pendingRouteMapSelection = null;
      _pendingRouteEndpointMove = null;
    });
    model.setDestination(place);
  }

  Future<bool> _confirmNewDestination(GeoLink link) async {
    final english = context.l10n.isEnglish;
    final position = link.place?.latLng;
    final name = link.query ??
        link.place?.displayName ??
        '${position!.latitude.toStringAsFixed(5)}, '
            '${position.longitude.toStringAsFixed(5)}';
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            scrollable: true,
            title: Text(english
                ? 'Replace current destination?'
                : 'Aktuelles Ziel ersetzen?'),
            content: Text(english
                ? 'This ends the current navigation. New destination:\n$name'
                : 'Die laufende Navigation wird beendet. Neues Ziel:\n$name'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(english ? 'Keep navigating' : 'Weiter navigieren'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(english ? 'Replace' : 'Ersetzen'),
              ),
            ],
          ),
        ) ??
        false;
  }

  /// The next long press on the map becomes the destination.
  void _promptMapSelection() {
    _nameNextMapSelection = true;
    scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(
        content: Text(context.l10n
            .tr('Gewünschtes Ziel auf der Karte lange antippen.'))));
  }

  Future<void> _receiveTransfer(Future<RouteTransfer> incoming) async {
    if (_transferDialogOpen) {
      try {
        await incoming;
      } catch (_) {}
      return;
    }
    _transferDialogOpen = true;
    try {
      final transfer = await incoming;
      if (!mounted) return;
      if (!widget.startupInteractionsEnabled) {
        _deferredTransfer = transfer;
        return;
      }
      final accepted =
          await showRouteImportDialog(context, transfer, mapViewModel);
      if (accepted && mounted)
        Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (error) {
      if (mounted)
        scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(
            content: Text(error is GpxImportException
                ? error.userMessage(english: context.l10n.isEnglish)
                : error is ExpiredRouteLinkException
                    ? (context.l10n.isEnglish
                        ? 'Link expired or unavailable. Create a new sharing link in RadlNavi.'
                        : 'Link abgelaufen oder nicht verfügbar. Bitte in RadlNavi einen neuen Teilen-Link erstellen.')
                    : (context.l10n.isEnglish
                        ? 'Route could not be opened. Please try importing it again.'
                        : 'Route konnte nicht geöffnet werden. Bitte erneut importieren.'))));
    } finally {
      _transferDialogOpen = false;
    }
  }

  @override
  void didUpdateWidget(MapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.startupInteractionsEnabled && _deferredTransfer != null) {
      final transfer = _deferredTransfer!;
      _deferredTransfer = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_receiveTransfer(Future.value(transfer)));
      });
    }
    if (widget.startupInteractionsEnabled && _deferredDestination != null) {
      final destination = _deferredDestination!;
      _deferredDestination = null;
      WidgetsBinding.instance.addPostFrameCallback(
          (_) => unawaited(_receiveDestination(destination)));
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _transferSubscription = RouteTransferIo.instance.incoming
        .listen((value) => unawaited(_receiveTransfer(value)));
    _destinationSubscription = RouteTransferIo.instance.destinations
        .listen((link) => unawaited(_receiveDestination(link)));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) RouteTransferIo.instance.start();
    });
    unawaited(_configureTextToSpeech());
    unawaited(_loadInitialCamera());
    // iOS only: creating MapLibre in the first layout pass can hit Mapbox GL (native map engine) during an unstable
    // UIKit/Metal window phase and abort on cold start; a short defer avoids that. Android is fine.
    if (Platform.isIOS) {
      _mountMapView = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Future<void>.delayed(const Duration(milliseconds: 200), () {
          if (mounted) setState(() => _mountMapView = true);
        });
      });
    } else {
      _mountMapView = true;
    }
  }

  Future<void> _loadInitialCamera() async {
    CameraPosition? savedCamera;
    try {
      final settings = await settingsStore.load();
      final latitude = settings.mapLatitude;
      final longitude = settings.mapLongitude;
      final zoom = settings.mapZoom;
      final bearing = settings.mapBearing ?? 0;
      if (latitude != null &&
          longitude != null &&
          zoom != null &&
          _isValidCoordinate(latitude, longitude) &&
          zoom.isFinite &&
          zoom >= 3 &&
          zoom <= 22 &&
          bearing.isFinite) {
        savedCamera = CameraPosition(
          target: LatLng(latitude, longitude),
          zoom: zoom,
          bearing: bearing,
        );
      }
    } catch (error, stackTrace) {
      log.w(
        'Loading saved map camera failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
    if (!mounted) return;
    setState(() {
      _savedInitialCamera = savedCamera;
      _initialCameraLoaded = true;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _themeController = context.read<AppThemeController?>();
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (_darkMapStyle == dark) return;
    _darkMapStyle = dark;
    _mapStyleFuture = _loadMapStyle(dark);
  }

  /// A style change recreates the native map. During navigation that cost the
  /// rider guidance and risked missing overlays, so automatic theme changes
  /// wait until navigation ends.
  void _syncThemeHold() {
    final model = _observedMapModel;
    if (!mounted || model == null) return;
    _themeController?.holdAutomaticChanges(model.navigationStarted);
  }

  void _onMapBackgroundChanged() {
    final background = _observedMapModel!.mapBackground;
    if (!mounted || _mapBackground == background) return;
    _mapBackground = background;
    _mapStyleFuture = _loadMapStyle(_darkMapStyle ?? false);
  }

  Future<void> _loadMapStyle(bool dark) async {
    final request = ++_mapStyleRequest;
    final background = _mapBackground;
    String style;
    try {
      style = await loadTextAsset(kOpenFreeMapLibertyStyleAsset);
    } catch (error, stackTrace) {
      log.w(
        'Loading bundled map style failed; falling back to asset path',
        error: error,
        stackTrace: stackTrace,
      );
      style = kOpenFreeMapLibertyStyleAsset;
    }
    if (style != kOpenFreeMapLibertyStyleAsset) {
      final bundled = style;
      style = dark ? createDarkMapStyle(style) : createCyclingMapStyle(style);
      switch (background) {
        case MapBackground.aerial:
          style = createAerialMapStyle(style);
        case MapBackground.cyclingRating:
          style = createCyclingRatingMapStyle(
            style,
            dark: dark,
            tilesUrl:
                await ratingTilesVersion.versionedUrl(kRadlNaviRatingTilesUrl),
          );
        case MapBackground.osm:
          // Unchanged OSM Liberty by day; the night map stays readable.
          if (!dark) style = bundled;
      }
    }
    // Loading and transforming the bundled style is asynchronous. If the
    // theme changes again while it is in progress, an older request must not
    // overwrite the style for the current theme when it finishes last.
    if (!mounted || request != _mapStyleRequest) return;
    setState(() {
      // Recreate the native map for a new style instead of changing the style
      // underneath in-flight layer operations. In particular on Android,
      // callbacks from the previous style can otherwise race the new style and
      // leave overlays missing or crash the native map renderer.
      _savedInitialCamera =
          _mapController?.cameraPosition ?? _savedInitialCamera;
      _mapStyleGeneration++;
      _mapController = null;
      _styleLoaded = false;
      _cameraReady = false;
      // The recreated native map needs the same first-update guard (iOS
      // SIGABRT in easeTo) as the initial map.
      _firstCameraUpdate = true;
      _cameraAnimationPending = false;
      _networkGeoJsonReady = false;
      _routingCoverageGeoJsonReady = false;
      _routeGeoJsonReady = false;
      _currentLocationGeoJsonReady = false;
      _drinkingWaterGeoJsonReady = false;
      _publicToiletsGeoJsonReady = false;
      _repairStationsGeoJsonReady = false;
      _examplePlacesGeoJsonReady = false;
      _secretTipsGeoJsonReady = false;
      _lastSyncedNetworkFingerprint = null;
      _lastRouteFingerprint = null;
      _mapStyleString = style;
      _renderedMapBackground = style == kOpenFreeMapLibertyStyleAsset
          ? MapBackground.osm
          : background;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _mapRenderDiagnostics.record('lifecycle: ${state.name}');
    // Screen-off rides: relates late prompts to the app state in the log.
    log.i('App lifecycle: ${state.name}');
    if (state != AppLifecycleState.resumed) _appReviewPrompt.cancel();
    // Inactive alone (notification shade, dialogs) is no time away.
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _observedMapModel?.appBackgrounded();
    } else if (state == AppLifecycleState.resumed) {
      _observedMapModel?.appResumed();
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _cameraSaveTimer?.cancel();
      unawaited(_persistCameraPosition());
      return;
    }
    if (state != AppLifecycleState.resumed ||
        !widget.startupInteractionsEnabled) return;

    // A suspended timer must not leave a stale statistic on the first frame.
    if (!mapViewModel.navigationPaused) _navigationRemaining.clear();

    if (displayCurrentLocationOnResume) {
      displayCurrentLocationOnResume = false;
      unawaited(_primeLocationOnStart(mapViewModel, permissionCheck: false));
    } else if (Platform.isAndroid) {
      unawaited(_refreshLocationOnResume(mapViewModel));
    }
  }

  @override
  void dispose() {
    _transferSubscription?.cancel();
    _destinationSubscription?.cancel();
    _navigationRemaining.dispose();
    _appReviewPrompt.dispose();
    _locationSubscription?.cancel();
    _drinkingWaterSubscription?.cancel();
    _routingRegionSubscription?.cancel();
    _publicToiletsSubscription?.cancel();
    _repairStationsSubscription?.cancel();
    _movementHeadingFreshnessTimer?.cancel();
    _overlaySyncRetryTimer?.cancel();
    _cameraSaveTimer?.cancel();
    _voiceSignalTimer?.cancel();
    _locationWatchdog?.cancel();
    _resetStalledGuidanceRecovery();
    _cancelAutomaticRerouting(resetAttempts: false);
    _stopVoiceGuidance();
    _observedMapModel?.removeListener(_onMapBackgroundChanged);
    _observedMapModel?.removeListener(_syncThemeHold);
    _mapBearingDegrees.dispose();
    _compassIdleTick.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _configureTextToSpeech() async {
    // A status message waiting for turn guidance follows once it is spoken.
    // A cancellation is no completion: then a newer prompt is speaking.
    _flutterTts.setCompletionHandler(_onSpeechFinished);
    _flutterTts.setErrorHandler((_) => _onSpeechFinished());
    try {
      await initializeNavigationAudio(_flutterTts, android: Platform.isAndroid);
    } catch (error, stackTrace) {
      log.w(
        'Text-to-speech initialization failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _showEnergySavingInfo(
    EnergySavingController energySaving,
  ) async {
    final english = context.l10n.isEnglish;
    final level = energySaving.batteryLevel;
    final reason = energySaving.automaticEnabled
        ? english
            ? 'It was activated automatically because the battery is at '
                '${level ?? 20}% or lower.'
            : 'Er wurde automatisch aktiviert, weil der Akku bei '
                '${level ?? 20} % oder darunter liegt.'
        : english
            ? 'It was activated manually in Settings.'
            : 'Er wurde manuell in den Einstellungen aktiviert.';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          english ? 'Energy saving mode active' : 'Energie sparen aktiv',
        ),
        content: Text(
          english
              ? '$reason MunichWays uses dark mode and updates location at '
                  'half the normal rate.'
              : '$reason MunichWays verwendet den Dunkelmodus und aktualisiert '
                  'den Standort halb so oft.',
        ),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await energySaving.disable();
            },
            child: Text(english ? 'Disable' : 'Deaktivieren'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(context.l10n.close),
          ),
        ],
      ),
    );
  }

  void _onSpeechFinished() {
    final pending = _speechQueue.finished();
    if (pending == null || !mounted) return;
    unawaited(_speak(pending,
        english: context.l10n.isEnglish, kind: NavigationSpeechKind.status));
  }

  Future<void> _speak(String text,
      {required bool english,
      String? Function()? resolveText,
      NavigationSpeechKind kind = NavigationSpeechKind.guidance}) async {
    if (_navigationSpeechPaused) return;
    if (!_speechQueue.request(kind, text, DateTime.now())) {
      log.i('Navigation speech waits for turn guidance: "$text"');
      return;
    }
    final generation = ++_speechRequestGeneration;
    final preparation = Stopwatch()..start();
    log.i('Navigation speech requested: $generation (${kind.name}) "$text", '
        'fix age ${_latestPosition == null ? -1 : DateTime.now().difference(_latestPosition!.timestamp).inMilliseconds} ms');
    try {
      await _flutterTts.setLanguage(english ? 'en-US' : 'de-DE');
      if (generation != _speechRequestGeneration ||
          !mounted ||
          _navigationSpeechPaused) return;
      // Keep navigation prompts at the TTS maximum. This is especially
      // important when the phone is muffled inside a handlebar bag.
      await _flutterTts.setVolume(1.0);
      if (generation != _speechRequestGeneration ||
          !mounted ||
          _navigationSpeechPaused) return;
      await _flutterTts.stop();
      if (generation != _speechRequestGeneration ||
          !mounted ||
          _navigationSpeechPaused) return;
      if (Platform.isIOS &&
          !await prepareIosNavigationAudio(
            _flutterTts,
            isCurrent: () =>
                generation == _speechRequestGeneration &&
                mounted &&
                !_navigationSpeechPaused,
          )) return;
      // A start preview can await native audio setup while the rider moves.
      // Select its turns again immediately before handing them to TTS.
      if (resolveText != null) {
        final currentText = resolveText();
        if (currentText == null) return;
        text = currentText;
      }
      log.i('Navigation speech handed to TTS: $generation, '
          'preparation ${preparation.elapsedMilliseconds} ms');
      final result = await _flutterTts.speak(text, focus: true);
      if (result != 1) {
        throw StateError('Voice guidance announcement was rejected');
      }
    } catch (error, stackTrace) {
      log.w(
        'Voice guidance announcement failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  bool get _navigationSpeechPaused {
    return mounted && mapViewModel.navigationPaused;
  }

  void _stopVoiceGuidance() {
    // Invalidate announcements which are still awaiting TTS setup. A plain
    // stop is insufficient: such a request could otherwise call speak after
    // navigation has already ended.
    _speechRequestGeneration++;
    _speechQueue.clear();
    unawaited(_flutterTts.stop());
  }

  void _toggleVoiceGuidance(
    MapScreenViewModel model, {
    required bool english,
  }) {
    final enabled = !model.voiceGuidanceEnabled;
    model.setVoiceGuidanceEnabled(enabled);
    if (enabled) {
      final position = _latestPosition;
      final announcedNextManeuver = position != null &&
          position.latitude.isFinite &&
          position.longitude.isFinite &&
          position.accuracy.isFinite &&
          position.accuracy <= 50 &&
          _announceCurrentGuidance(
            model,
            latlong2.LatLng(position.latitude, position.longitude),
            position.speed,
            repeat: true,
          );
      if (!announcedNextManeuver) {
        unawaited(_speak(
          english ? 'Voice guidance enabled.' : 'Sprachansagen aktiviert.',
          english: english,
          kind: NavigationSpeechKind.status,
        ));
      }
      _armVoiceSignalWarning(model);
    } else {
      _voiceSignalTimer?.cancel();
      _stopVoiceGuidance();
    }
  }

  void _endRoute(MapScreenViewModel model) {
    _navigationRemaining.clear();
    _appReviewPrompt.cancel();
    _navigationMotion.reset();
    _navigationCameraFollow.reset();
    _preserveNavigationZoom = false;
    _voiceGuidance.reset();
    _navigationStartGate.reset();
    _resetStalledGuidanceRecovery();
    _initialGuidanceAnnouncementPending = false;
    _firstInstructionGate.clear();
    _gpsQualityWarning.reset();
    _voiceSignalTimer?.cancel();
    _cancelAutomaticRerouting();
    if (_nextManeuver != null) {
      setState(() => _nextManeuver = null);
    }
    _stopVoiceGuidance();
    model.clearDestination();
    unawaited(_updateLocationStream(model));
    // Native tracking changes can finish without onCameraMove. Explicitly
    // publish the retained bearing so the compass remains visible when the
    // route ends on a rotated map.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_syncCompassBearingFromMap());
      _compassIdleTick.value++;
    });
  }

  // Only the orange arrival button calls this; the close/cancel action does not.
  void _finishRoute(MapScreenViewModel model) {
    if (!model.navigationStarted || model.destination == null) return;
    _endRoute(model);
    unawaited(_appReviewPrompt.destinationFinished());
  }

  void _showInfo(BuildContext context) {
    _appReviewPrompt.cancel();
    showMapInfoSheet(context, settingsDiagnostics: () {
      final model = mapViewModel;
      final english = context.l10n.isEnglish;
      String label(String de, String en) => english ? en : de;
      String flag(bool value) =>
          value ? (english ? 'Yes' : 'Ja') : (english ? 'No' : 'Nein');
      final energy = context.read<EnergySavingController>();
      return {
        label('Routenempfehlung', 'Route recommendation'):
            model.routeRecommendation?.name ?? '—',
        label('Zoomtasten anzeigen', 'Show zoom buttons'):
            flag(model.showZoomButtons),
        label('Energie sparen', 'Save energy'): flag(energy.effectiveEnabled),
        label('Darstellung gewählt', 'Selected appearance'):
            context.read<AppThemeController>().preference.name,
        label('Automatische Neuberechnung', 'Automatic rerouting'):
            flag(model.automaticReroutingEnabled),
        label('Position der Kartentasten', 'Map button position'):
            model.sidePanelEdge.name,
        label('Sprache gewählt', 'Selected language'):
            context.read<AppLocaleController>().language.name,
        label('Radl-Vorrang-Netz', 'Priority cycle network'):
            flag(model.isRadlvorrangnetzVisible),
        label('Weitere Strecken', 'Other routes'):
            flag(model.isGesamtnetzVisible),
        label('Sprachansagen aktiviert', 'Voice guidance enabled'):
            flag(model.voiceGuidanceEnabled),
      };
    }, runtimeDiagnostics: () {
      final model = mapViewModel;
      final english = context.l10n.isEnglish;
      String label(String de, String en) => english ? en : de;
      String flag(bool value) =>
          value ? (english ? 'Yes' : 'Ja') : (english ? 'No' : 'Nein');
      return {
        label('Initialdaten geladen', 'Initial data loaded'):
            flag(model.initialLoadComplete),
        label('Ladevorgang aktiv', 'Loading'): flag(model.loading),
        label('Radwegbewertungen vorhanden', 'Cycle network ratings present'):
            flag(model.hasRatings),
        label('Routenmodus', 'Routing mode'): model.routingMode.name,
        label('BRouter-Profil', 'BRouter profile'): model.bRouterProfile.name,
        label('Routenstatus', 'Route state'): model.route.state.name,
        label('Komfortdatenstatus', 'Comfort data state'):
            model.route.comfortState.name,
        label('Navigation gestartet', 'Navigation started'):
            flag(model.navigationStarted),
        label('Navigation pausiert', 'Navigation paused'):
            flag(model.navigationPaused),
        label('Sprachführung verfügbar', 'Voice guidance available'):
            flag(model.voiceGuidanceAvailable),
        label('Standortmodus', 'Location mode'): model.locationState.name,
        label('Frisches nutzbares GPS-Signal', 'Fresh usable GPS fix'):
            flag(_hasFreshNavigationFix),
        label('GPS-Genauigkeit (m)', 'GPS accuracy (m)'):
            _latestPosition?.accuracy.toStringAsFixed(1) ?? '—',
        label('Letztes angenommenes GPS-Update (UTC)',
                'Last accepted GPS update (UTC)'):
            _lastAcceptedLocationUpdate?.toUtc().toIso8601String() ?? '—',
        label('Neuberechnung läuft', 'Rerouting in progress'):
            flag(_automaticRerouteInFlight),
        label('App-Lebenszyklus', 'App lifecycle'):
            WidgetsBinding.instance.lifecycleState?.name ?? '—',
        label('Kartenstil bereit', 'Map style ready'): flag(_styleLoaded),
        label('Kartenkamera bereit', 'Map camera ready'): flag(_cameraReady),
        label('Standort-Zeichenlauf aktiv', 'Location render active'):
            flag(_locationRenderRunning),
        label('Standort zum Zeichnen ausstehend', 'Location render pending'):
            flag(_pendingPosition != null),
        label('Kameraänderung aktiv', 'Camera update active'):
            flag(_cameraUpdateRunning),
        label('Kameraänderung ausstehend', 'Camera update pending'):
            flag(_pendingCameraUpdate != null),
        ..._mapRenderDiagnostics.snapshot(english: english),
      };
    });
  }

  void _showSettings(BuildContext context, MapScreenViewModel model) {
    _appReviewPrompt.cancel();
    showMapSettingsSheet(context, model,
        onReloadMapData: () => _reloadMapData(model));
  }

  void _pauseNavigation(MapScreenViewModel model) {
    if (!model.navigationActive) return;
    model.pauseNavigation();
    _navigationRemaining.setPaused(true);
    _resetStalledGuidanceRecovery();
    _cancelAutomaticRerouting(resetAttempts: false);
    _voiceSignalTimer?.cancel();
    _stopVoiceGuidance();
  }

  void _stopFollowingForMapInspection(MapScreenViewModel model) {
    _navigationCameraFollow.recordInteraction(DateTime.now());
    _smoothedMovementBearing = null;
    _lastLocationCameraPosition = null;
    _lastLocationCameraBearing = null;
    if (model.navigationStarted) {
      _preserveNavigationZoom = true;
    }
    model.onUserStoppedFollowingLocation();
  }

  Future<void> _syncCompassBearingFromMap() async {
    final controller = _mapController;
    if (controller == null || !mounted) return;
    final pos = await controller.queryCameraPosition();
    if (!mounted || pos == null) return;
    final bearing = pos.bearing;
    if ((bearing - _mapBearingDegrees.value).abs() < 0.5) return;
    _mapBearingDegrees.value = bearing;
  }

  @override
  Widget build(BuildContext context) {
    final statusBarBackground = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF0B1218)
        : Colors.white;
    return ChangeNotifierProvider<MapScreenViewModel>(
      create: (BuildContext _) {
        final model = widget.createViewModel?.call() ?? MapScreenViewModel();
        mapViewModel = model;
        _observedMapModel = model;
        model.addListener(_onMapBackgroundChanged);
        _onMapBackgroundChanged();
        model.addListener(_syncThemeHold);
        model.startInitialLoad();

        model.errorMsgs.listen((errorMsg) {
          _appReviewPrompt.cancel();
          scaffoldMessengerKey.currentState!.hideCurrentSnackBar();
          scaffoldMessengerKey.currentState!.showSnackBar(SnackBar(
            content: Text(errorMsg),
            duration: Duration(seconds: 2),
          ));
          // `announce` also works with the older Flutter SDK used by the 3.0 CI job.
          // ignore: deprecated_member_use
          SemanticsService.announce(errorMsg, TextDirection.ltr);
        });
        model.showLocationPermissionDialog.listen((_) {
          if (!mounted) return;
          MapLocationDialogs.showPermissionRequestDialog(
            this.context,
            markRecheckLocationOnResume: () {
              displayCurrentLocationOnResume = true;
            },
          );
        });
        model.showEnableLocationServiceDialog.listen((_) {
          if (!mounted) return;
          MapLocationDialogs.showEnableLocationServiceDialog(
            this.context,
            markRecheckLocationOnResume: () {
              displayCurrentLocationOnResume = true;
            },
          );
        });
        model.currentLocationBtnClickedStream
            .listen((latlong2.LatLng location) {
          final controller = _mapController;
          if (controller == null) return;
          if (!_isValidCoordinate(location.latitude, location.longitude))
            return;
          final currentZoom = _safeZoom(controller.cameraPosition?.zoom);
          unawaited(_scheduleCameraUpdate(
            CameraUpdate.newLatLngZoom(
              LatLng(location.latitude, location.longitude),
              max(currentZoom, 17),
            ),
          ));
        });
        model.destinationStream.listen((Place place) {
          if (!mounted) return;
          _navigationRemaining.clear();
          _navigationMotion.reset();
          if (!model.navigationStarted) {
            _navigationCameraFollow.reset();
            _preserveNavigationZoom = false;
          }
          _voiceGuidance.reset();
          _navigationStartGate.reset();
          _resetStalledGuidanceRecovery();
          _initialGuidanceAnnouncementPending = false;
          _firstInstructionGate.clear();
          _gpsQualityWarning.reset();
          _cancelAutomaticRerouting();
          if (_nextManeuver != null && mounted) {
            setState(() => _nextManeuver = null);
          }
          _stopVoiceGuidance();
          final controller = _mapController;
          if (controller == null) return;
          if (!_isValidCoordinate(
              place.latLng.latitude, place.latLng.longitude)) {
            return;
          }
          final currentZoom = _safeZoom(controller.cameraPosition?.zoom);
          unawaited(_scheduleCameraUpdate(
            CameraUpdate.newLatLngZoom(
              LatLng(place.latLng.latitude, place.latLng.longitude),
              currentZoom,
            ),
          ));
        });
        model.routeStream.listen((MapRoute route) {
          if (!mounted) return;
          _navigationRemaining.clear();
          final position = _latestPosition;
          if (model.navigationStarted) {
            if (!_automaticRerouteInFlight &&
                _automaticRerouteRetryAt != null &&
                route.state == MapRouteState.SHOWN) {
              // A manual route/variant succeeded during the retry cooldown.
              // Do not replace it again when the old retry becomes due.
              _cancelAutomaticRerouting();
            }
            if (position != null) {
              _refreshVoiceGuidance(model, position);
            }
            // A refreshed route must not trigger the pre-navigation overview
            // camera. It races with the zoom from _startNavigation and can leave
            // active navigation zoomed out to the full route bounds.
            return;
          }
          final controller = _mapController;
          if (controller == null || route.route == null) return;
          final validPoints = route.route!.points
              .where((p) => _isValidCoordinate(p.latitude, p.longitude))
              .toList();
          if (validPoints.isEmpty) return;

          if (validPoints.length == 1) {
            final currentZoom = _safeZoom(controller.cameraPosition?.zoom);
            unawaited(_scheduleCameraUpdate(
              CameraUpdate.newLatLngZoom(
                LatLng(validPoints.first.latitude, validPoints.first.longitude),
                currentZoom,
              ),
            ));
            return;
          }

          final bounds = _boundsFor(validPoints);
          unawaited(_scheduleCameraUpdate(
            CameraUpdate.newLatLngBounds(
              bounds,
              left: 24,
              top: 24,
              right: 24,
              bottom: 24,
            ),
          ));
        });
        return model;
      },
      child: Consumer<MapScreenViewModel>(
        builder: (context, model, child) {
          _navigationRemaining.setPaused(model.navigationPaused);
          if (widget.startupInteractionsEnabled &&
              !kStoreScreenshots &&
              !_locationPrimeStarted) {
            _locationPrimeStarted = true;
            // Start only once the notice is closed, independently of style/data.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && widget.startupInteractionsEnabled) {
                unawaited(_primeLocationOnStart(model));
              }
            });
          }
          final energySaving =
              context.watch<EnergySavingController?>()?.effectiveEnabled ??
                  false;
          if (energySaving != _energySavingWasActive) {
            _energySavingWasActive = energySaving;
            if (energySaving) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                unawaited(_speak(
                  energySavingAnnouncement(context.l10n.isEnglish),
                  english: context.l10n.isEnglish,
                  kind: NavigationSpeechKind.status,
                ));
              });
            }
          }
          if (_locationSubscription != null &&
              _locationStreamUsesEnergySaving != energySaving) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) unawaited(_updateLocationStream(model));
            });
          }
          final mapStyleGeneration = _mapStyleGeneration;
          if (_styleLoaded && !_mapReadyNotified) {
            _mapReadyNotified = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              model.onMapReady();
            });
          }
          _scheduleOverlaySync(model);
          _scheduleCameraPerspective(model);

          if (widget.startupInteractionsEnabled &&
              model.initialRatingsLoadFailed &&
              !_initialRatingsRetryOffered) {
            _initialRatingsRetryOffered = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _offerInitialRatingsReload(model);
            });
          }

          if (kStoreScreenshots &&
              _storeScreenshotNetworkSynced &&
              !_storeScreenshotIdleCameraDone &&
              !_storeScreenshotIdleCameraScheduled &&
              _mapController != null &&
              _mountMapView) {
            _storeScreenshotIdleCameraScheduled = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              unawaited(_applyStoreScreenshotIdleCamera());
            });
          }

          final storeIdleReady = kStoreScreenshots &&
              _styleLoaded &&
              !model.loading &&
              model.storeScreenshotLocationPrimeComplete &&
              _storeScreenshotNetworkSynced &&
              _storeScreenshotIdleCameraDone &&
              model.destination == null &&
              model.route.state == MapRouteState.NO_ROUTE;

          final storeRouteReady = kStoreScreenshots &&
              model.route.state == MapRouteState.SHOWN &&
              model.route.route != null &&
              model.route.route!.points.isNotEmpty &&
              _storeScreenshotRouteVisualReady;
          final bottomActionRowPadding = _mapAttributionExpanded
              ? kMapBottomActionRowExpandedPadding
              : kMapBottomActionRowCollapsedPadding;

          final media = MediaQuery.of(context);
          final anchor = navigationMapAnchor(
            height: media.size.height,
            top: media.padding.top + _guidanceHeight + 16,
            bottom: media.padding.bottom + (_navigationPanelHeight ?? 180) + 36,
          );
          final insets = model.navigationStarted
              ? EdgeInsets.only(
                  top: (2 * anchor - media.size.height)
                      .clamp(0.0, media.size.height - 1),
                  bottom: (media.size.height - 2 * anchor)
                      .clamp(0.0, media.size.height - 1))
              : EdgeInsets.zero;
          if (_navigationInsets != insets) {
            _navigationInsets = insets;
            _cameraPerspectiveSyncPending = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) unawaited(_flushPendingCameraUpdate());
            });
          }

          // Attribution belongs below the measured guidance card, including
          // when its text grows or navigation is paused.
          final attributionTop =
              model.navigationStarted && model.destination != null
                  ? 8 + _guidanceHeight + 8
                  : 0.0;

          final content = ScaffoldMessenger(
            key: scaffoldMessengerKey,
            child: Scaffold(
              key: scaffoldKey,
              // Keep the native map surface stable while the keyboard animates.
              // Only the Flutter controls above it avoid the keyboard.
              resizeToAvoidBottomInset: false,
              body: Stack(
                children: [
                  const StreetDetailsModalListener(),
                  if (!_mountMapView || _mapStyleString == null)
                    Positioned.fill(
                      child: ColoredBox(
                        color: statusBarBackground,
                        child: Center(
                          child: const SizedBox(
                            width: 32,
                            height: 32,
                            child: CircularProgressIndicator(strokeWidth: 3),
                          ),
                        ),
                      ),
                    ),
                  if (_mountMapView &&
                      _mapStyleString != null &&
                      _initialCameraLoaded)
                    Listener(
                      onPointerDown: (event) {
                        _navigationTiltGesture = model.map3dEnabled;
                        _navigationCameraFollow.pointerDown(
                            event.pointer, DateTime.now());
                        _stopFollowingForMapInspection(model);
                      },
                      onPointerUp: (event) => _navigationCameraFollow.pointerUp(
                          event.pointer, DateTime.now()),
                      onPointerCancel: (event) => _navigationCameraFollow
                          .pointerUp(event.pointer, DateTime.now()),
                      child: RepaintBoundary(
                        key: _mapLibreViewKey,
                        child: MapLibreMap(
                          key: ValueKey(mapStyleGeneration),
                          // Use Android's TextureView backing to bypass
                          // VirtualDisplay buffer loss after screen unlock
                          // (flutter/flutter#172641). Ignored on iOS and web.
                          androidView: const AndroidMapView(
                            surface: AndroidMapSurface.textureView,
                          ),
                          styleString: _mapStyleString!,
                          initialCameraPosition: _savedInitialCamera ??
                              CameraPosition(
                                target: LatLng(
                                  _stachus.latitude,
                                  _stachus.longitude,
                                ),
                                zoom: 15,
                              ),
                          // Native MapLibre compass (default on) duplicates [MapCompassControl].
                          compassEnabled: false,
                          tiltGesturesEnabled: model.map3dEnabled,
                          trackCameraPosition: true,
                          minMaxZoomPreference:
                              const MinMaxZoomPreference(3, 22),
                          attributionButtonMargins: const Point(-200, -200),
                          myLocationEnabled: false,
                          myLocationTrackingMode:
                              _trackingModeFor(model.locationState),
                          myLocationRenderMode:
                              _renderModeFor(model.locationState),
                          onMapCreated: (controller) {
                            if (!mounted ||
                                mapStyleGeneration != _mapStyleGeneration) {
                              return;
                            }
                            _mapController = controller;
                            _mapRenderDiagnostics.record('map created');
                          },
                          onStyleLoadedCallback: () {
                            if (!mounted ||
                                mapStyleGeneration != _mapStyleGeneration) {
                              return;
                            }
                            final c = _mapController;
                            _mapRenderDiagnostics.record('style loaded');
                            Future<void> afterStyle() async {
                              if (c != null) {
                                // Remove overlay layers before re-adding after style load.
                                if (_networkGeoJsonReady) {
                                  await _removeNetworkGeoJsonLayers(c);
                                }
                                if (_routeGeoJsonReady) {
                                  await _removeRouteGeoJsonLayers(c);
                                }
                              }
                              _networkGeoJsonReady = false;
                              _routingCoverageGeoJsonReady = false;
                              _routeGeoJsonReady = false;
                              _currentLocationGeoJsonReady = false;
                              _drinkingWaterGeoJsonReady = false;
                              _publicToiletsGeoJsonReady = false;
                              _repairStationsGeoJsonReady = false;
                              _examplePlacesGeoJsonReady = false;
                              _secretTipsGeoJsonReady = false;
                              if (!mounted ||
                                  mapStyleGeneration != _mapStyleGeneration ||
                                  !identical(c, _mapController)) {
                                return;
                              }
                              // Style rebuild clears native annotations; drop stale handles.
                              _routePlanSymbols.clear();
                              _routeWaypointImages.clear();
                              _routePointImages.clear();
                              _streetDetailsByLineId.clear();
                              _lastSyncedNetworkFingerprint = null;
                              _lastRouteFingerprint = null;
                              setState(() {
                                _styleLoaded = true;
                                _appliedNavigationInsets = null;
                                _cameraReady = false;
                                _cameraAnimationPending = false;
                                // Ratings are optional background content. The
                                // map is usable as soon as its style is ready.
                                _initialContentReady = true;
                                if (kStoreScreenshots) {
                                  _storeScreenshotNetworkSynced = false;
                                  _storeScreenshotIdleCameraDone = false;
                                  _storeScreenshotIdleCameraScheduled = false;
                                  _storeScreenshotRouteVisualReady = false;
                                }
                              });
                              _scheduleOverlaySync(model);
                              _scheduleRoutingCoverageSync();
                              _startRoutingCoverageLoad();
                              _scheduleDrinkingWaterSync();
                              _schedulePublicToiletsSync();
                              _scheduleRepairStationsSync();
                              unawaited(_syncExamplePlaces());
                              unawaited(_syncSecretTips());
                              _startDrinkingWaterLoad();
                              _startPublicToiletsLoad();
                              _startRepairStationsLoad();
                              final position = _latestPosition;
                              if (position != null) {
                                _pendingPosition = position;
                              }
                              unawaited(_activateCameraAfterStyle(model));
                            }

                            unawaited(afterStyle());
                          },
                          onMapLongClick: (screenPoint, latLng) {
                            unawaited(
                              _handleMapLongPress(
                                model,
                                screenPoint,
                                latlong2.LatLng(
                                  latLng.latitude,
                                  latLng.longitude,
                                ),
                              ),
                            );
                          },
                          onCameraMove: (CameraPosition position) {
                            if (mapStyleGeneration != _mapStyleGeneration)
                              return;
                            _savedInitialCamera = position;
                            _mapRenderDiagnostics.cameraMoved();
                            if (_navigationTiltGesture ||
                                _navigationCameraFollow.interacting) {
                              model.recordNavigationTilt(position.tilt);
                            }
                            _mapBearingDegrees.value = position.bearing;
                            model.onMapCenterChanged(latlong2.LatLng(
                              position.target.latitude,
                              position.target.longitude,
                            ));
                          },
                          onCameraIdle: () {
                            if (mapStyleGeneration != _mapStyleGeneration)
                              return;
                            _mapRenderDiagnostics.cameraIdle();
                            _cameraAnimationPending = false;
                            if (_navigationTiltGesture) {
                              final tilt = _mapController?.cameraPosition?.tilt;
                              if (tilt != null)
                                model.recordNavigationTilt(tilt);
                              _navigationTiltGesture = false;
                            }
                            _compassIdleTick.value++;
                            _activateCamera(model);
                            _scheduleCameraPerspective(model);
                            unawaited(_flushPendingCameraUpdate());
                            _scheduleCameraPersistence();
                          },
                          onMapIdle: () {
                            if (mapStyleGeneration == _mapStyleGeneration) {
                              _mapRenderDiagnostics.mapIdle();
                            }
                          },
                        ),
                      ),
                    ),
                  if (model.locationState ==
                          LocationState.FOLLOW_AND_ROTATE_MAP &&
                      _movementHeadingAvailable)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Align(
                          alignment: Alignment(
                              0,
                              model.navigationStarted
                                  ? (2 * anchor - media.size.height) /
                                      (media.size.height - 36)
                                  : 0),
                          child: DecoratedBox(
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black26,
                                  blurRadius: 4,
                                  offset: Offset(0, 1),
                                ),
                              ],
                            ),
                            child: const SizedBox(
                              width: 36,
                              height: 36,
                              child: Icon(
                                Icons.navigation,
                                color: Color(0xff1976d2),
                                size: 25,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (Platform.isAndroid)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: MediaQuery.paddingOf(context).top,
                      child: ColoredBox(color: statusBarBackground),
                    ),
                  Positioned.fill(
                    bottom: MediaQuery.viewInsetsOf(context).bottom,
                    child: SafeArea(
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          if (model.destination != null &&
                              _styleLoaded &&
                              _mapController != null)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: MapDestinationOffScreenOverlay(
                                  mapLayerKey: _mapLibreViewKey,
                                  controller: _mapController,
                                  destination: model.destination!,
                                  bottomActionRowPadding:
                                      bottomActionRowPadding,
                                ),
                              ),
                            ),
                          if (model.navigationStarted &&
                              model.destination != null)
                            Positioned(
                              top: 8,
                              left: 12,
                              right: 12,
                              child: MapOverlaySizeObserver(
                                onHeightChanged: (height) {
                                  if (mounted && _guidanceHeight != height) {
                                    setState(() => _guidanceHeight = height);
                                  }
                                },
                                child: MapNavigationHeaderBar(
                                  guidanceOnly: true,
                                  model: model,
                                  onRefreshRoute: () =>
                                      _refreshRouteAndResumeNavigation(model),
                                  onEditRoute: () => _openRoutePlanner(model),
                                  onStartNavigation: () async {
                                    if (model.navigationStarted) return;
                                    await _startNavigation(model);
                                  },
                                  onToggleVoiceGuidance: () =>
                                      _toggleVoiceGuidance(
                                    model,
                                    english: context.l10n.isEnglish,
                                  ),
                                  onPauseNavigation: () =>
                                      _pauseNavigation(model),
                                  onShowInfo: () => _showInfo(context),
                                  onShowSettings: () =>
                                      _showSettings(context, model),
                                  onEndRoute: () => _endRoute(model),
                                  onFinishRoute: () => _finishRoute(model),
                                  nextManeuver: _nextManeuver,
                                ),
                              ),
                            ),
                          Positioned(
                            top: attributionTop,
                            left: 0,
                            right: 72,
                            child: IgnorePointer(
                              ignoring: !_mapAttributionExpanded,
                              child: MapAttribution(
                                expanded: _mapAttributionExpanded,
                                inline: true,
                                background: _renderedMapBackground,
                              ),
                            ),
                          ),
                          MapSideActionButtons(
                            model: model,
                            onShowMaps: () {
                              _appReviewPrompt.cancel();
                              showMapLayersSheet(context, model);
                            },
                            mapController: _mapController,
                            mapBearingDegrees: _mapBearingDegrees,
                            compassIdleTick: _compassIdleTick,
                            bottomActionRowPadding:
                                kMapBottomActionRowCollapsedPadding,
                            additionalBottomOffset:
                                _sideControlsAdditionalBottomOffset(
                              context,
                              model,
                            ),
                            onNorthUp: () async {
                              _navigationTiltGesture = false;
                              _stopFollowingForMapInspection(model);
                              model.onCompassNorthUpPressed();
                              final c = _mapController;
                              final camera = c?.cameraPosition;
                              if (camera != null) {
                                await _scheduleCameraUpdate(
                                  CameraUpdate.newCameraPosition(CameraPosition(
                                    target: camera.target,
                                    zoom: _safeZoom(camera.zoom),
                                    bearing: 0,
                                    tilt: 0,
                                  )),
                                );
                                await _syncCompassBearingFromMap();
                              }
                            },
                            queryMapBearingDegrees: () async {
                              final c = _mapController;
                              if (c == null) return null;
                              final pos = await c.queryCameraPosition();
                              return pos?.bearing;
                            },
                            onPressLocation: () async {
                              await model.onPressLocationBtn();
                              if (!mounted) return;
                              await _applyNativeLocationTracking(model);
                              await _updateLocationStream(model);
                            },
                          ),
                          Positioned(
                            top: attributionTop +
                                (_mapAttributionExpanded ? 0 : 28),
                            right: 12,
                            child: MapOverlayButton(
                              tooltip: context.l10n.isEnglish
                                  ? 'Map attribution'
                                  : 'Kartenquellen',
                              isActive: _mapAttributionExpanded,
                              size: 28,
                              tapTargetSize: 48,
                              onPressed: () => setState(() {
                                _mapAttributionExpanded =
                                    !_mapAttributionExpanded;
                              }),
                              child: Text(
                                '©',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: _mapAttributionExpanded
                                      ? AppColors.mapButtonForegroundActive
                                      : Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          if (energySaving)
                            Positioned(
                              top: attributionTop +
                                  (_mapAttributionExpanded ? 56 : 84),
                              right: 12,
                              child: IconButton.filled(
                                style: IconButton.styleFrom(
                                  backgroundColor: AppColors.munichWaysOrange,
                                  foregroundColor: AppColors.heroForeground,
                                ),
                                tooltip: context.l10n.isEnglish
                                    ? 'Energy saving mode active'
                                    : 'Energie sparen aktiv',
                                onPressed: () => _showEnergySavingInfo(
                                  context.read<EnergySavingController>(),
                                ),
                                icon: const Icon(Icons.battery_saver),
                              ),
                            ),
                          if (model.destination != null ||
                              model.initialRatingsLoadFailed)
                            MapBottomActionButtons(
                              model: model,
                              showSearch: false,
                              onPlanRoute: () => _openRoutePlanner(model),
                              onSelectOnMap: () {
                                _nameNextMapSelection = true;
                              },
                              searchCenterProvider: () {
                                final position = _latestPosition;
                                return position == null
                                    ? null
                                    : latlong2.LatLng(
                                        position.latitude,
                                        position.longitude,
                                      );
                              },
                              onPressLocation: () async {
                                await model.onPressLocationBtn();
                                if (!mounted) return;
                                await _applyNativeLocationTracking(model);
                                await _updateLocationStream(model);
                              },
                              onReloadNetwork: () =>
                                  _reloadRadnetzAfterInitialFailure(model),
                              attributionExpanded: _mapAttributionExpanded,
                              onNavigationBarHeightChanged: (height) {
                                if (!mounted ||
                                    _navigationPanelHeight == height) return;
                                setState(() => _navigationPanelHeight = height);
                              },
                              onToggleAttribution: () => setState(() {
                                _mapAttributionExpanded =
                                    !_mapAttributionExpanded;
                              }),
                              navigationBar: model.destination == null
                                  ? null
                                  : MapRouteStartPanel(
                                      model: model,
                                      builder: (collapsed, toggle) =>
                                          ValueListenableBuilder<
                                              NavigationRemaining?>(
                                        valueListenable: _navigationRemaining,
                                        builder: (context, remaining, child) =>
                                            MapNavigationHeaderBar(
                                          remaining: remaining,
                                          showGuidance: false,
                                          collapsed: collapsed,
                                          onToggleCollapsed: toggle,
                                          model: model,
                                          onRefreshRoute: () =>
                                              _refreshRouteAndResumeNavigation(
                                                  model),
                                          onEditRoute: () =>
                                              _openRoutePlanner(model),
                                          onStartNavigation: () async {
                                            if (model.navigationStarted) return;
                                            await _startNavigation(model);
                                          },
                                          onToggleVoiceGuidance: () =>
                                              _toggleVoiceGuidance(
                                            model,
                                            english: context.l10n.isEnglish,
                                          ),
                                          onPauseNavigation: () =>
                                              _pauseNavigation(model),
                                          onShowInfo: () => _showInfo(context),
                                          onShowSettings: () =>
                                              _showSettings(context, model),
                                          onEndRoute: () => _endRoute(model),
                                          onFinishRoute: () =>
                                              _finishRoute(model),
                                          nextManeuver: _nextManeuver,
                                        ),
                                      ),
                                    ),
                            ),
                          if (_initialContentReady &&
                              !model.navigationStarted &&
                              model.destination == null &&
                              _pendingRouteMapSelection == null)
                            MapHomeDestinationSheet(
                              searchCenter: _latestPosition == null
                                  ? null
                                  : latlong2.LatLng(
                                      _latestPosition!.latitude,
                                      _latestPosition!.longitude,
                                    ),
                              onSelected: (selection) {
                                if (selection is Place) {
                                  model.setDestination(selection);
                                } else if (selection is SavedRoute) {
                                  model.setSavedRoutePlan(selection);
                                }
                              },
                              onPlanRoute: () => _openRoutePlanner(model),
                              onNearbySelected: (type) =>
                                  _navigateToNearbyPoi(model, type),
                              showNearby: _showNearbyPois,
                              onSelectOnMap: _promptMapSelection,
                              onShowInfo: () => _showInfo(context),
                              onToggleAttribution: () => setState(() {
                                _mapAttributionExpanded =
                                    !_mapAttributionExpanded;
                              }),
                              onShowSettings: () =>
                                  _showSettings(context, model),
                              attributionExpanded: _mapAttributionExpanded,
                            ),
                          if (_pendingRouteMapSelection case final selection?)
                            MapRouteSelectionPanel(
                              type: selection.type,
                              onCancel: () => setState(() {
                                _pendingRouteMapSelection = null;
                              }),
                            ),
                          if (kStoreScreenshots) ...[
                            StoreScreenshotMapReadySemantics(
                              storeIdleReady: storeIdleReady,
                              storeRouteReady: storeRouteReady,
                            ),
                            StoreScreenshotControls(model: model),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (model.loading)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: MapReloadingBanner(
                        message: model.initialLoadComplete
                            ? context.l10n.reloadingMap
                            : context.l10n.loadingRatingsInBackground,
                      ),
                    ),
                ],
              ),
            ),
          );
          return Focus(
            skipTraversal: true,
            includeSemantics: false,
            onKeyEvent: (_, __) {
              _appReviewPrompt.cancel();
              return KeyEventResult.ignored;
            },
            child: Listener(
              onPointerDown: (_) => _appReviewPrompt.cancel(),
              onPointerSignal: (_) => _appReviewPrompt.cancel(),
              child: content,
            ),
          );
        },
      ),
    );
  }

  Future<void> _applyStoreScreenshotIdleCamera() async {
    if (!mounted || !kStoreScreenshots || _storeScreenshotIdleCameraDone) {
      return;
    }
    final c = _mapController;
    if (c == null) return;
    try {
      await c.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(_stachus.latitude, _stachus.longitude),
            zoom: 14,
            bearing: 0,
          ),
        ),
      );
    } catch (_) {
      // Map may not be ready; idle semantics will not flip and the test can time out.
    }
    if (!mounted) return;
    setState(() {
      _storeScreenshotIdleCameraDone = true;
    });
  }

  MyLocationTrackingMode _trackingModeFor(LocationState state) {
    return MyLocationTrackingMode.none;
  }

  MyLocationRenderMode _renderModeFor(LocationState state) {
    return MyLocationRenderMode.normal;
  }

  /// On Android the widget-property update for tracking mode may race with the
  /// platform channel; calling the controller directly guarantees it is applied.
  Future<void> _applyNativeLocationTracking(MapScreenViewModel model) async {
    try {
      await _mapController?.updateMyLocationTrackingMode(
        _trackingModeFor(model.locationState),
      );
    } catch (error, stackTrace) {
      // A map being replaced (style switch, dispose) must not stop callers
      // from starting the location stream afterwards.
      log.d(
        'native location tracking update skipped',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  LocationSettings _locationSettings({
    required bool keepNavigationAliveInBackground,
    required bool energySaving,
  }) {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
        intervalDuration: trackingIntervalForEnergySaving(energySaving),
        foregroundNotificationConfig: keepNavigationAliveInBackground
            ? ForegroundNotificationConfig(
                notificationTitle: context.l10n.isEnglish
                    ? 'MunichWays navigation'
                    : 'MunichWays Navigation',
                notificationText: context.l10n.isEnglish
                    ? 'Voice guidance and location remain active'
                    : 'Sprachansagen und Standort bleiben aktiv',
                notificationChannelName:
                    context.l10n.isEnglish ? 'Navigation' : 'Navigation',
                enableWakeLock: true,
                setOngoing: true,
                color: AppColors.mapAccentColor,
              )
            : null,
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return iosNavigationLocationSettings(
        navigationActive: keepNavigationAliveInBackground,
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 0,
    );
  }

  /// [restart] replaces a subscription even with unchanged settings: after
  /// location was switched off, or when the platform stream stopped silently.
  Future<void> _updateLocationStream(MapScreenViewModel model,
      {bool restart = false}) async {
    final generation = ++_locationStreamGeneration;
    if (model.locationState == LocationState.NOT_AVAILABLE) {
      _locationWatchdog?.cancel();
      _locationWatchdog = null;
      final subscription = _locationSubscription;
      _locationSubscription = null;
      _locationStreamUsesBackgroundNavigation = false;
      _locationStreamUsesEnergySaving = false;
      _lastAcceptedLocationUpdate = null;
      await subscription?.cancel();
      return;
    }
    final shouldKeepNavigationAliveInBackground =
        (defaultTargetPlatform == TargetPlatform.android ||
                defaultTargetPlatform == TargetPlatform.iOS) &&
            model.navigationStarted;
    final energySaving =
        context.read<EnergySavingController?>()?.effectiveEnabled ?? false;
    _updateLocationWatchdog(model);
    final action = locationStreamAction(
      hasStream: _locationSubscription != null,
      streamUsesService: _locationStreamUsesBackgroundNavigation,
      streamUsesEnergySaving: _locationStreamUsesEnergySaving,
      serviceWanted: shouldKeepNavigationAliveInBackground,
      energySaving: energySaving,
      restart: restart,
      serviceStartAllowed: _locationForegroundServiceAllowed,
    );
    if (action == LocationStreamAction.keep) return;
    if (action == LocationStreamAction.deferUntilVisible) {
      // The return to the app rebuilds it (_refreshLocationOnResume).
      log.i('Location stream restart deferred until the app is visible');
      return;
    }
    var useService = action == LocationStreamAction.startWithService;
    final previousSubscription = _locationSubscription;
    if (previousSubscription != null) {
      _locationSubscription = null;
      await previousSubscription.cancel();
      if (!mounted || generation != _locationStreamGeneration) return;
      // The screen may have gone off while the old stream was cancelled.
      useService = useService && _locationForegroundServiceAllowed;
    }
    if (shouldKeepNavigationAliveInBackground && !useService) {
      log.i('Location stream without background service until the app is '
          'visible');
    }
    _locationStreamUsesBackgroundNavigation = useService;
    _locationStreamUsesEnergySaving = energySaving;
    _lastAcceptedLocationUpdate = null;
    _locationStreamStartedAt = DateTime.now();

    _locationSubscription = Geolocator.getPositionStream(
      locationSettings: _locationSettings(
        keepNavigationAliveInBackground: useService,
        energySaving: energySaving,
      ),
    ).listen(
      (position) {
        final receivedAt = DateTime.now();
        if (!shouldAcceptTrackingUpdate(
          energySaving: energySaving,
          previousUpdate: _lastAcceptedLocationUpdate,
          currentUpdate: receivedAt,
        )) {
          return;
        }
        if (!isFreshCachedPosition(position.timestamp, DateTime.now()) ||
            !isUsableMapPosition(
              latitude: position.latitude,
              longitude: position.longitude,
              accuracy: position.accuracy,
            )) {
          return;
        }
        _lastAcceptedLocationUpdate = receivedAt;
        context
            .read<AppThemeController>()
            .updateLocation(position.latitude, position.longitude);
        handleLocationFix(model, position);
      },
      onError: (Object error, StackTrace stackTrace) {
        log.w('location stream error', error: error, stackTrace: stackTrace);
      },
      // Recovery is left to the watchdog and the return to the app.
      onDone: () => log.i('Location stream ended'),
    );
  }

  /// Runs while navigating: a stream that delivered nothing for this long is
  /// rebuilt, e.g. after location was briefly switched off.
  static const _locationSilenceBeforeRestart = Duration(seconds: 20);

  void _updateLocationWatchdog(MapScreenViewModel model) {
    if (!model.navigationStarted) {
      _locationWatchdog?.cancel();
      _locationWatchdog = null;
      return;
    }
    _locationWatchdog ??= Timer.periodic(
        const Duration(seconds: 10), (_) => _checkLocationStream(model));
  }

  void _checkLocationStream(MapScreenViewModel model) {
    if (!mounted ||
        !model.navigationStarted ||
        model.locationState == LocationState.NOT_AVAILABLE) {
      _locationWatchdog?.cancel();
      _locationWatchdog = null;
      return;
    }
    if (!_locationStreamSilent(_locationSilenceBeforeRestart)) return;
    // Only in the foreground: Android forbids starting the location foreground
    // service from the background, and iOS may not resume updates there. The
    // return to the app restarts a silent stream instead.
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    log.i('Location stream silent during navigation; restarting');
    unawaited(_updateLocationStream(model, restart: true));
  }

  static bool get _locationForegroundServiceAllowed =>
      canStartLocationForegroundService(
          platform: defaultTargetPlatform,
          lifecycle: WidgetsBinding.instance.lifecycleState);

  bool _locationStreamSilent(Duration silence) => isLocationStreamSilent(
      lastFix: _lastAcceptedLocationUpdate,
      streamStartedAt: _locationStreamStartedAt,
      now: DateTime.now(),
      silence: silence);

  /// One accepted stream fix: navigation first, then (coalesced) rendering.
  @visibleForTesting
  void handleLocationFix(MapScreenViewModel model, Position position) {
    _logLocationFixGap(position);
    _latestPosition = position;
    unawaited(_updateNearbyPoiAvailability(position));
    _pendingPosition = position;
    _processNavigationFix(model, position);
    unawaited(_drainLocationUpdates(model));
  }

  /// Guidance, rerouting and stop progress for one fix, on arrival. Native map
  /// calls can lag, e.g. while the screen is off; rendering coalesces fixes
  /// and must never delay or skip the evaluation of a spoken instruction.
  void _processNavigationFix(MapScreenViewModel model, Position position) {
    if (!mounted || identical(position, _lastNavigationFix)) return;
    _lastNavigationFix = position;
    if (position.accuracy > 50) {
      if (!model.navigationPaused) _navigationRemaining.clear();
      _navigationMotion.reset();
      return;
    }
    model.updateWaypointProgress(
        latlong2.LatLng(position.latitude, position.longitude));
    _refreshVoiceGuidance(model, position);
  }

  /// Coordinate-free evidence for delayed guidance after stops or screen-off.
  void _logLocationFixGap(Position position) {
    final previous = _latestPosition;
    if (previous == null || !mapViewModel.navigationStarted) return;
    final gap = position.timestamp.difference(previous.timestamp);
    final age = DateTime.now().difference(position.timestamp);
    if (gap > const Duration(seconds: 3) || age > const Duration(seconds: 3)) {
      log.i('GPS fix gap ${gap.inMilliseconds} ms, '
          'fix age ${age.inMilliseconds} ms, '
          'accuracy ${position.accuracy.toStringAsFixed(0)} m');
    }
  }

  Future<void> _drainLocationUpdates(MapScreenViewModel model) async {
    if (_locationRenderRunning ||
        !mounted ||
        !_styleLoaded ||
        !_cameraReady ||
        _mapController == null) {
      return;
    }
    _locationRenderRunning = true;
    try {
      while (_pendingPosition != null) {
        final position = _pendingPosition!;
        _pendingPosition = null;
        await renderLocation(model, position);
      }
    } finally {
      _locationRenderRunning = false;
    }
  }

  @visibleForTesting
  Future<void> renderLocation(
    MapScreenViewModel model,
    Position position,
  ) async {
    if (!mounted) return;
    _updateMovementHeadingAvailability(position);
    if (!isUsableMapPosition(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: position.accuracy,
    )) {
      return;
    }

    final rawPosition = latlong2.LatLng(position.latitude, position.longitude);
    final reliableForNavigation = position.accuracy <= 50;
    // Stream fixes were already evaluated on arrival; this covers the others.
    _processNavigationFix(model, position);

    final controller = _mapController;
    if (!mounted || !_styleLoaded || !_cameraReady || controller == null) {
      return;
    }
    var displayedPosition = rawPosition;
    final routePoints = model.route.route?.points;
    if (reliableForNavigation &&
        model.navigationStarted &&
        routePoints != null &&
        routePoints.length >= 2) {
      final snapDistance = (position.accuracy * 1.5).clamp(15.0, 30.0);
      displayedPosition = RoutePositionSnapper.snap(
        rawPosition,
        routePoints,
        maxDistanceMeters: snapDistance,
      );
    }

    final mapPosition = LatLng(
      displayedPosition.latitude,
      displayedPosition.longitude,
    );
    try {
      await _mapRenderDiagnostics.track(
          'position layer',
          () => _showCurrentLocation(controller, mapPosition,
              accuracyMeters: position.accuracy));
    } catch (error, stackTrace) {
      // Since maplibre_gl 0.28 a missing source throws on Android instead of
      // being skipped. Re-create the dot on the next fix, but keep following
      // the rider with the camera below.
      _currentLocationGeoJsonReady = false;
      log.d(
        'position layer update skipped while map is updating',
        error: error,
        stackTrace: stackTrace,
      );
    }
    if (!mounted || !identical(controller, _mapController)) return;
    try {
      final state = model.locationState;
      if (state != LocationState.FOLLOW &&
          state != LocationState.FOLLOW_AND_ROTATE_MAP) {
        _smoothedMovementBearing = null;
        _lastLocationCameraPosition = null;
        _lastLocationCameraBearing = null;
        return;
      }
      if (state == LocationState.FOLLOW) {
        _smoothedMovementBearing = null;
      }

      // Let queued camera resets finish before using the current zoom for GPS.
      if (_cameraUpdateRunning || _pendingCameraUpdate != null) return;

      var bearing = state == LocationState.FOLLOW_AND_ROTATE_MAP
          ? _mapBearingDegrees.value
          : 0.0;
      final headingAvailable = _hasReliableMovementHeading(position);
      if (state == LocationState.FOLLOW_AND_ROTATE_MAP && headingAvailable) {
        bearing = _smoothBearing(
          _smoothedMovementBearing,
          position.heading,
        );
        _smoothedMovementBearing = bearing;
      }

      final previousPosition = _lastLocationCameraPosition;
      final movedMeters = previousPosition == null
          ? double.infinity
          : Geolocator.distanceBetween(
              previousPosition.latitude,
              previousPosition.longitude,
              displayedPosition.latitude,
              displayedPosition.longitude,
            );
      final previousBearing = _lastLocationCameraBearing;
      final bearingDelta = previousBearing == null
          ? double.infinity
          : ((bearing - previousBearing + 540) % 360 - 180).abs();
      final minimumMovementMeters = (position.accuracy * 0.25).clamp(3.0, 10.0);
      if (movedMeters < minimumMovementMeters &&
          (state != LocationState.FOLLOW_AND_ROTATE_MAP || bearingDelta < 5) &&
          cameraTiltMatches(controller.cameraPosition?.tilt,
              navigationCameraTilt(model) ?? 0)) {
        return;
      }

      await _mapRenderDiagnostics.track(
          'position camera',
          () => controller.moveCamera(
                CameraUpdate.newCameraPosition(
                  navigationCameraPosition(
                    model,
                    target: mapPosition,
                    zoom: _safeZoom(controller.cameraPosition?.zoom),
                    bearing: bearing,
                  ),
                ),
              ));
      _lastLocationCameraPosition = displayedPosition;
      _lastLocationCameraBearing = bearing;
      _scheduleCameraPerspective(model);
    } catch (error, stackTrace) {
      log.d(
        'render location skipped while map is updating',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _showCurrentLocation(
    MapLibreMapController controller,
    LatLng position, {
    required double accuracyMeters,
  }) async {
    final geoJson = {
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'geometry': {
            'type': 'Point',
            'coordinates': [position.longitude, position.latitude],
          },
          'properties': <String, dynamic>{
            'accuracyRadius': accuracyCircleRadiusAtZoom0(
                accuracyMeters: accuracyMeters, latitude: position.latitude),
          },
        },
      ],
    };
    if (!_currentLocationGeoJsonReady) {
      // Check native state so a partially failed setup recovers instead of
      // failing every fix with a duplicate source.
      final sources = await controller.getSourceIds();
      if (sources.contains(_kCurrentLocationSourceId)) {
        await controller.setGeoJsonSource(_kCurrentLocationSourceId, geoJson);
      } else {
        await controller.addGeoJsonSource(_kCurrentLocationSourceId, geoJson);
      }
      final layers = await controller.getLayerIds();
      if (!layers.contains(_kCurrentLocationAccuracyLayerId)) {
        // Light blue accuracy circle below the dot, in metres on the map.
        await controller.addCircleLayer(
          _kCurrentLocationSourceId,
          _kCurrentLocationAccuracyLayerId,
          const CircleLayerProperties(
            circleRadius: [
              'interpolate',
              ['exponential', 2],
              ['zoom'],
              0,
              ['get', 'accuracyRadius'],
              22,
              [
                '*',
                ['get', 'accuracyRadius'],
                4194304
              ],
            ],
            circleColor: '#1976d2',
            circleOpacity: 0.15,
            circleStrokeWidth: 1,
            circleStrokeColor: '#1976d2',
            circleStrokeOpacity: 0.35,
          ),
          belowLayerId: layers.contains(_kCurrentLocationLayerId)
              ? _kCurrentLocationLayerId
              : null,
        );
      }
      if (layers.contains(_kCurrentLocationLayerId)) {
        _currentLocationGeoJsonReady = true;
        return;
      }
      await controller.addCircleLayer(
        _kCurrentLocationSourceId,
        _kCurrentLocationLayerId,
        const CircleLayerProperties(
          circleRadius: 8,
          circleColor: '#1976d2',
          circleStrokeWidth: 4,
          circleStrokeColor: '#ffffff',
        ),
      );
      _currentLocationGeoJsonReady = true;
      return;
    }
    await controller.setGeoJsonSource(_kCurrentLocationSourceId, geoJson);
  }

  bool _hasReliableMovementHeading(Position position) =>
      hasReliableMovementHeading(
        accuracy: position.accuracy,
        heading: position.heading,
        headingAccuracy: position.headingAccuracy,
        speed: position.speed,
      );

  void _updateMovementHeadingAvailability(Position position) {
    _movementHeadingFreshnessTimer?.cancel();
    final available = _hasReliableMovementHeading(position);
    if (_movementHeadingAvailable != available && mounted) {
      setState(() => _movementHeadingAvailable = available);
    }
    if (!available) return;
    _movementHeadingFreshnessTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted || !_movementHeadingAvailable) return;
      setState(() => _movementHeadingAvailable = false);
    });
  }

  double _smoothBearing(double? previous, double target) {
    if (previous == null) return target;
    final delta = (target - previous + 540) % 360 - 180;
    return (previous + delta * 0.25 + 360) % 360;
  }

  void _refreshVoiceGuidance(
    MapScreenViewModel model,
    Position position,
  ) {
    // Map rendering may still be draining an older fix after routing finishes.
    final latest = _latestPosition;
    if (latest != null && latest.timestamp.isAfter(position.timestamp)) {
      position = latest;
    }
    if (!mounted ||
        model.navigationPaused ||
        !position.latitude.isFinite ||
        !position.longitude.isFinite ||
        !position.accuracy.isFinite ||
        position.accuracy > 50 ||
        DateTime.now().difference(position.timestamp) >
            const Duration(seconds: 15)) {
      return;
    }

    // A usable fix ends the GPS warning, also while a committed off-route
    // episode keeps its other state until the recalculation.
    if (_gpsWarningDisplay != null) {
      if (identical(_reroutingDisplay, _gpsWarningDisplay)) {
        _reroutingDisplay = null;
      }
      _gpsWarningDisplay = null;
    }
    _armVoiceSignalWarning(model);
    final rawPosition = latlong2.LatLng(position.latitude, position.longitude);
    _motionSample = _navigationMotion.update(rawPosition, position.accuracy,
        now: position.timestamp);
    final now = DateTime.now();
    if (_pendingRouteMapSelection == null &&
        !_nameNextMapSelection &&
        _navigationMotion.isMovingAt(now) &&
        _navigationCameraFollow.shouldResume(
            now: now, fixTime: position.timestamp, motion: _motionSample) &&
        model.resumeNavigationCameraFollowing()) {
      _navigationCameraFollow.reset();
    }
    if (!model.navigationStarted) {
      _navigationStartGate.reset();
    }
    final guidanceRouteChanged = _voiceGuidance.setRoute(
      model.navigationStarted ? model.route.route : null,
      initialPosition: rawPosition,
      intermediateDestinationNames:
          model.waypoints.map((place) => place.displayName).toList(),
    );
    if (guidanceRouteChanged) {
      if (model.navigationStarted && (diagnosticLogging || kDebugMode)) {
        // Shows extra turns from a start placed beside the cycle path. Built
        // only where it is logged: it projects and lists the whole route.
        log.i('Guidance route: '
            '${_voiceGuidance.routeDiagnostics(rawPosition)}');
      }
      // Discard old-route speech still waiting for native audio setup.
      _stopVoiceGuidance();
      _initialGuidanceAnnouncementPending = model.navigationStarted;
      // A first turn right after the new start is named at once (#312).
      _closeTurnAnnouncementPending = model.navigationStarted;
      _unreliableGuidanceAnnounced = false;
      _resetStalledGuidanceRecovery();
      if (model.navigationStarted &&
          model.voiceGuidanceEnabled &&
          model.route.state == MapRouteState.SHOWN &&
          !model.voiceGuidanceAvailable) {
        // A BRouter fallback must never silently replace spoken navigation.
        unawaited(_speak(
            context.l10n.isEnglish
                ? 'No turn directions are available for this route. Please watch the map.'
                : 'Für diese Route sind keine Abbiegeansagen verfügbar. Bitte Karte beachten.',
            english: context.l10n.isEnglish,
            kind: NavigationSpeechKind.status));
      }
    }
    _voiceGuidance.updateBigJunctionPosition(rawPosition,
        fixTime: position.timestamp,
        horizontalAccuracyMeters: position.accuracy);
    if (_voiceGuidance.recoverAfterGpsGap(rawPosition,
        fixTime: position.timestamp,
        horizontalAccuracyMeters: position.accuracy,
        allowRecovery:
            !_automaticRerouteInFlight && !_automaticRerouteCommitted)) {
      log.i('GPS gap: guidance re-anchored after confirmed forward fixes; '
          'fix age ${DateTime.now().difference(position.timestamp).inMilliseconds} ms');
      _cancelAutomaticRerouting(resetAttempts: false);
      _resetStalledGuidanceRecovery();
      _initialGuidanceAnnouncementPending = true;
    }
    _voiceGuidance.updateTravelDirection(
      rawPosition,
      _navigationMotion.bearingAt(DateTime.now()),
      movementStart: _navigationMotion.movementStart,
      directionConfirmed: _navigationMotion.directionConfirmed,
    );
    // Fix movement for diagnostics: displacement against Doppler speed
    // separates drift while standing from lag and from a parallel way.
    final previousFix = _previousGuidanceFix;
    _previousGuidanceFix = (position: rawPosition, time: position.timestamp);
    if (model.navigationStarted) {
      final trustNote = _voiceGuidance.observeFix(rawPosition,
          fixTime: position.timestamp,
          speedMetersPerSecond: position.speed,
          horizontalAccuracyMeters: position.accuracy);
      if (trustNote != null) {
        log.i('Position trust: $trustNote, ${_screenStateDiagnostics()}');
      }
      // The signal alone decides, never the distance from the route (#316).
      final warn = _gpsQualityWarning.update(
        now: position.timestamp,
        horizontalAccuracyMeters: position.accuracy,
        speedMetersPerSecond: position.speed,
        movedMeters: previousFix == null
            ? null
            : const latlong2.Distance(roundResult: false)
                .distance(previousFix.position, rawPosition),
        screenOn: _screenOn,
        riding: !_voiceGuidance.riderStationary && !_gpsStationary,
        offRoute:
            _offRouteEpisodeActive || _voiceGuidance.finalDestinationReached,
      );
      final signalNote = _gpsQualityWarning.note;
      if (signalNote != null) {
        log.i('$signalNote, ${_screenStateDiagnostics()}');
      }
      if (warn && model.voiceGuidanceEnabled) {
        final english = context.l10n.isEnglish;
        log.i('GPS quality warning: signal poor for '
            '${_gpsQualityWarning.poorFor.inSeconds} s, '
            '${_gpsQualityWarning.poorReason}, '
            'reference ${_gpsQualityWarning.referenceAccuracyMeters.toStringAsFixed(0)} m, '
            '${_screenStateDiagnostics()}');
        unawaited(_speak(GpsQualityWarning.message(english: english),
            english: english, kind: NavigationSpeechKind.status));
      }
    }
    var routeGuidanceDisplay = model.navigationStarted
        ? _voiceGuidance.display(
            rawPosition,
            english: context.l10n.isEnglish,
            speedMetersPerSecond: position.speed,
          )
        : null;
    // Capture the first match for this fix. Recovery may make additional
    // display passes; they must not make an ambiguous first match look certain.
    final remaining = _voiceGuidance.remainingEstimate;
    final startGateWasWaiting = model.navigationStarted &&
        !_voiceGuidance.finalDestinationReached &&
        !_navigationStartGate.released;
    final waitingForInitialDirection = model.navigationStarted &&
        !_voiceGuidance.finalDestinationReached &&
        _navigationStartGate.isWaiting(rawPosition);
    if (startGateWasWaiting && !waitingForInitialDirection) {
      log.i(
        'Navigation start gate released: '
        '${_navigationStartGate.distanceFromStartMeters.toStringAsFixed(1)} m, '
        'accuracy ${position.accuracy.toStringAsFixed(1)} m, '
        'speed ${position.speed.toStringAsFixed(1)} m/s',
      );
    }
    if (waitingForInitialDirection) {
      _resetStalledGuidanceRecovery();
      if (_offRouteEpisodeActive || _reroutingDisplay != null) {
        _cancelAutomaticRerouting(resetAttempts: false);
      }
    } else {
      _updateAutomaticRerouting(model, rawPosition, position);
      routeGuidanceDisplay = _recoverPersistentGuidanceStall(
        model,
        position,
        rawPosition,
        routeGuidanceDisplay,
      );
    }
    if (!waitingForInitialDirection && _initialGuidanceAnnouncementPending) {
      // After a recalculation the first instruction waits until it fits the
      // rider's position and direction (see FirstInstructionGate).
      final gate = _offRouteEpisodeActive
          ? null
          : _firstInstructionGate.evaluate(
              now: position.timestamp,
              positionConsistent: _voiceGuidance.positionConsistent,
              stationary: _voiceGuidance.riderStationary,
              wrongDirection: _voiceGuidance.wrongDirection,
              directionDeviation:
                  _voiceGuidance.travelDeviationFromRoute(rawPosition),
              nextManeuverMeters: _voiceGuidance.nextManeuverDistance,
            );
      if (gate?.note case final note?) {
        log.i('First instruction after recalculation: $note, '
            '${_voiceGuidance.guidanceDiagnostics}');
      }
      if (gate?.action != FirstInstructionAction.wait) {
        _initialGuidanceAnnouncementPending = false;
        final newRoute = _closeTurnAnnouncementPending;
        _closeTurnAnnouncementPending = false;
        _firstInstructionGate.clear();
        if (gate?.action == FirstInstructionAction.announce) {
          _announceCurrentGuidance(model, rawPosition, position.speed,
              announceCloseTurn: newRoute);
        }
      }
    }
    final nextManeuver = model.navigationStarted
        ? _voiceGuidance.finalDestinationReached
            ? routeGuidanceDisplay
            : waitingForInitialDirection
                ? VoiceGuidanceDisplay(
                    text: context.l10n.navigationStartGuidance,
                    type: 'map',
                    mapReason: VoiceGuidanceMapReason.navigationStart,
                  )
                : _reroutingDisplay ?? routeGuidanceDisplay
        : null;
    if (nextManeuver != _nextManeuver) {
      setState(() => _nextManeuver = nextManeuver);
    }
    _navigationRemaining.update(
      model.navigationStarted &&
              !model.navigationPaused &&
              !_offRouteEpisodeActive &&
              !_automaticRerouteInFlight &&
              model.route.state == MapRouteState.SHOWN
          ? remaining
          : null,
      fixTime: position.timestamp,
    );
    if (model.navigationStarted &&
        model.voiceGuidanceEnabled &&
        !_automaticRerouteCommitted &&
        (!waitingForInitialDirection ||
            _voiceGuidance.finalDestinationReached)) {
      final instruction = _voiceGuidance.update(
        rawPosition,
        english: context.l10n.isEnglish,
        speedMetersPerSecond: position.speed,
      );
      if (instruction != null) {
        // Coordinate-free timing evidence for field tests (e.g. after stops).
        log.i('Navigation instruction: "$instruction" '
            '(${_voiceGuidance.guidanceDiagnostics}, '
            'speed ${position.speed.toStringAsFixed(1)} m/s, '
            'accuracy ${position.accuracy.toStringAsFixed(0)} m, '
            'fix age ${DateTime.now().difference(position.timestamp).inMilliseconds} ms)');
        if (instruction.startsWith('Keine Ansage') ||
            instruction.startsWith('No directions')) {
          unawaited(_zoomOutAfterMissingDirections());
        }
        unawaited(_speak(
          instruction,
          english: context.l10n.isEnglish,
        ));
      }
      if (diagnosticLogging) {
        // Every fix in the last 80 m before a turn: progress jumps, GPS lag
        // and departure after a stop become visible in diagnostic builds.
        final approach = _voiceGuidance.approachDiagnostics();
        if (approach != null) {
          final moved = previousFix == null
              ? '-'
              : '${const latlong2.Distance(roundResult: false).distance(previousFix.position, rawPosition).toStringAsFixed(1)} m '
                  'in ${(position.timestamp.difference(previousFix.time).inMilliseconds / 1000).toStringAsFixed(1)} s';
          log.i('Guidance fix: $approach, moved $moved, '
              '${_screenStateDiagnostics()}, '
              'speed ${position.speed.toStringAsFixed(1)} m/s, '
              'accuracy ${position.accuracy.toStringAsFixed(0)} m, '
              'fix age ${DateTime.now().difference(position.timestamp).inMilliseconds} ms');
        }
      }
    }
  }

  VoiceGuidanceDisplay? _recoverPersistentGuidanceStall(
    MapScreenViewModel model,
    Position position,
    latlong2.LatLng rawPosition,
    VoiceGuidanceDisplay? display,
  ) {
    // Off-route, ambiguous and missing guidance form one unresolved episode.
    // A temporary status label must not reset its time and movement budget.
    final detectedStallReason = recoverableGuidanceStall(
      display,
      voiceGuidanceAvailable: model.voiceGuidanceAvailable,
      offRoute: _voiceGuidance.isOffRouteForRerouting(rawPosition,
          horizontalAccuracyMeters: position.accuracy),
      healthyMapProgress: _voiceGuidance.hasHealthyMapProgress(rawPosition),
    );
    final stallReason = model.navigationActive &&
            !_voiceGuidance.finalDestinationReached &&
            model.route.state == MapRouteState.SHOWN &&
            !_automaticRerouteInFlight
        ? detectedStallReason
        : null;
    if (stallReason != _activeGuidanceStallReason) {
      log.i(
        stallReason == null
            ? 'Guidance stall ended'
            : 'Guidance stall started: ${stallReason.name}',
      );
      _activeGuidanceStallReason = stallReason;
    }
    final shouldRecover = _stalledGuidanceRecoveryGate.update(
      stalled: stallReason != null,
      // Drift while standing is no movement towards a recalculation.
      motion: _voiceGuidance.riderStationary
          ? const NavigationMotionSample()
          : _motionSample,
    );
    if (!shouldRecover) return display;

    log.i(
      'Recovering stalled guidance after persistent map-only fallback',
    );

    final recovery = _voiceGuidance.recoverGuidance(
      rawPosition,
      horizontalAccuracyMeters: position.accuracy,
      english: context.l10n.isEnglish,
      speedMetersPerSecond: position.speed,
    );
    final recoveredDisplay = recovery.display;
    if (!recovery.requiresReroute) {
      log.i('Stalled guidance recovered locally');
      _cancelAutomaticRerouting(resetAttempts: false);
      _announceCurrentGuidance(model, rawPosition, position.speed);
      return recoveredDisplay;
    }

    if (model.automaticReroutingEnabled &&
        !_automaticReroutingSuspended &&
        !_automaticRerouteInFlight) {
      log.i('Guidance remains unusable; recalculating route');
      _automaticRerouteCommitted = true;
      unawaited(_performAutomaticReroute(model));
    } else if (!_automaticRerouteCommitted) {
      if (_automaticReroutingSuspended && model.automaticReroutingEnabled) {
        // The pause notice covers this; it is never repeated.
        _announceReroutingPaused(model);
      } else {
        final message = context.l10n.isEnglish
            ? 'No reliable directions. Please watch the map.'
            : 'Keine zuverlässigen Hinweise. Bitte Karte beachten.';
        if (_unreliableGuidanceAnnounced) {
          _setReroutingDisplay(message);
        } else {
          _unreliableGuidanceAnnounced = true;
          _announceNavigationStatus(model, message);
        }
      }
    }
    return recoveredDisplay;
  }

  void _resetStalledGuidanceRecovery() {
    _stalledGuidanceRecoveryGate.reset();
    _activeGuidanceStallReason = null;
  }

  /// Whether the app is in front, which during navigation means screen on.
  static bool get _screenOn =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  /// Screen state for coordinate-free logs.
  static String _screenStateDiagnostics() =>
      _screenOn ? 'screen on' : 'screen off/background';

  bool _announceCurrentGuidance(
    MapScreenViewModel model,
    latlong2.LatLng position,
    double speedMetersPerSecond, {
    bool repeat = false,
    bool announceCloseTurn = false,
  }) {
    if (!mounted ||
        !model.navigationActive ||
        !model.voiceGuidanceEnabled ||
        !model.voiceGuidanceAvailable) {
      return false;
    }
    final english = context.l10n.isEnglish;
    final instruction = _voiceGuidance.announceCurrentManeuver(
      position,
      english: english,
      speedMetersPerSecond: speedMetersPerSecond,
      repeat: repeat,
      announceCloseTurn: announceCloseTurn,
    );
    if (instruction != null) {
      if (!repeat) {
        log.i('Navigation instruction: "$instruction" '
            '(current, ${_voiceGuidance.guidanceDiagnostics})');
      }
      unawaited(_speak(instruction, english: english));
      return true;
    }
    return false;
  }

  bool _announceNavigationStartPreview(MapScreenViewModel model) {
    final route = model.route.route;
    final english = context.l10n.isEnglish;
    String? currentPreview() {
      if (!_hasFreshNavigationFix ||
          !model.navigationActive ||
          !model.voiceGuidanceEnabled ||
          !model.voiceGuidanceAvailable ||
          !identical(route, model.route.route)) return null;
      final position = _latestPosition!;
      final current = latlong2.LatLng(position.latitude, position.longitude);
      _voiceGuidance.setRoute(
        route,
        initialPosition: current,
        intermediateDestinationNames:
            model.waypoints.map((place) => place.displayName).toList(),
      );
      _voiceGuidance.updateBigJunctionPosition(current,
          fixTime: position.timestamp,
          horizontalAccuracyMeters: position.accuracy);
      return _voiceGuidance.startPreview(english: english, position: current);
    }

    final preview = currentPreview();
    if (preview == null) return false;
    unawaited(_speak(preview, english: english, resolveText: currentPreview));
    return true;
  }

  void _updateAutomaticRerouting(
    MapScreenViewModel model,
    latlong2.LatLng routePosition,
    Position gpsPosition,
  ) {
    if (!model.navigationActive || _automaticRerouteInFlight) return;
    if (_voiceGuidance.inBigJunction) {
      _cancelAutomaticRerouting(resetAttempts: false);
      return;
    }
    // Deliver an elapsed warning before considering a resumed recalculation.
    _offRouteAnnouncement.retryIfDue();
    // A failed recalculation keeps the previous route. Once the rider is back
    // on it with usable guidance, the pending retry is obsolete; it would only
    // replace a working route or exhaust the automatic attempts offline.
    if (_automaticRerouteRetryAt != null &&
        _hasFreshNavigationFix &&
        _healthyOnRetainedRoute(model, routePosition, gpsPosition)) {
      log.i('Back on the retained route; pending recalculation cancelled');
      _cancelAutomaticRerouting(resetAttempts: false);
      _initialGuidanceAnnouncementPending = true;
    }
    // A committed off-route timer may expire during a stop or GPS outage.
    // Resume it on the next confirmed movement, rather than leaving a spent
    // timer and a committed flag that permanently block every recovery path.
    if (automaticRerouteRecoveryDue(
        navigationActive: model.navigationStarted,
        automaticEnabled: model.automaticReroutingEnabled,
        suspended: _automaticReroutingSuspended,
        inFlight: _automaticRerouteInFlight,
        freshFix: _hasFreshNavigationFix,
        moving: !_gpsStationary,
        destinationReached: _voiceGuidance.finalDestinationReached,
        committedTimerElapsed: _automaticRerouteCommitted &&
            _automaticRerouteTimer?.isActive == false,
        retryAt: _automaticRerouteRetryAt,
        now: DateTime.now())) {
      unawaited(_performAutomaticReroute(model));
      return;
    }
    if (_voiceGuidance.finalDestinationReached) {
      if (_offRouteEpisodeActive || _reroutingDisplay != null) {
        _cancelAutomaticRerouting(resetAttempts: false);
      }
      return;
    }
    if (_automaticRerouteRetryAt != null) return;
    final isOffRoute = _voiceGuidance.isOffRouteForRerouting(
      routePosition,
      horizontalAccuracyMeters: gpsPosition.accuracy,
    );
    // A recalculation waiting for a consistent position retries every fix.
    if (_reroutePostponedSince != null &&
        (_automaticRerouteCommitted || isOffRoute)) {
      unawaited(_performAutomaticReroute(model));
      return;
    }
    if (!model.navigationStarted || !isOffRoute) {
      if (model.navigationStarted) {
        if (!isOffRoute &&
            !_gpsStationary &&
            (recoverableGuidanceStall(
                    _voiceGuidance.display(routePosition,
                        english: context.l10n.isEnglish),
                    voiceGuidanceAvailable: model.voiceGuidanceAvailable,
                    healthyMapProgress:
                        _voiceGuidance.hasHealthyMapProgress(routePosition)) ==
                null)) {
          _recordOnRouteProgress(routePosition);
        }
      }
      if (_offRouteEpisodeActive || _reroutingDisplay != null) {
        if (_automaticRerouteCommitted &&
            model.navigationStarted &&
            model.automaticReroutingEnabled &&
            !_automaticReroutingSuspended) {
          return;
        }
        _cancelAutomaticRerouting(resetAttempts: false);
      }
      return;
    }
    // A stop or a gap between confirmed movements pauses the episode. It
    // must not repeatedly restart the warning and recalculation delays.
    // Drift while standing can look like movement; Doppler speed cannot.
    if (_gpsStationary || _voiceGuidance.riderStationary) return;
    _lastOnRoutePosition = null;
    _onRouteSinceReroute = null;
    if (_offRouteEpisodeActive) return;

    _offRouteEpisodeActive = true;
    _automaticRerouteCommitted = false;
    // Off-route detection requires a fresh, usable fix, so this is the route,
    // not the GPS signal (#269). The signal warning covers missing fixes.
    final missedTurn = _voiceGuidance.leftRouteAtTurn();
    final timing = offRouteTiming(missedTurn: missedTurn);
    log.i('Off route${missedTurn ? ' at a turn' : ''}: warning after '
        '${timing.announcement.inSeconds} s, recalculation after '
        '${timing.reroute.inSeconds} s');
    _offRouteDisplayTimer = Timer(_offRouteDisplayDelay, () {
      if (!_stillOffRoute(model)) return;
      _setReroutingDisplay(
        context.l10n.isEnglish
            ? missedTurn
                ? 'Missed turn'
                : 'Off route'
            : missedTurn
                ? 'Abbiegung verpasst'
                : 'Route verlassen',
      );
      unawaited(_zoomOutAfterMissingDirections());
    });

    // Three consecutive recalculations only pause automation for this
    // navigation. While paused, keep the map status useful but do not annoy a
    // rider without a phone mount with more off-route announcements.
    if (_automaticReroutingSuspended && model.automaticReroutingEnabled) {
      _announceReroutingPaused(model);
      return;
    }

    _offRouteAnnouncement.schedule(timing.announcement, () {
      if (!_stillOffRoute(model)) return false;
      final automatic =
          model.automaticReroutingEnabled && !_automaticReroutingSuspended;
      _automaticRerouteCommitted = automatic;
      final english = context.l10n.isEnglish;
      final left = english
          ? missedTurn
              ? 'Missed turn.'
              : 'Off route.'
          : missedTurn
              ? 'Abbiegung verpasst.'
              : 'Route verlassen.';
      final message = english
          ? automatic
              ? '$left Recalculating automatically shortly.'
              : left
          : automatic
              ? '$left Automatische Neuberechnung in Kürze.'
              : left;
      _setReroutingDisplay(message);
      log.i('Off-route warning ready: automatic $automatic, '
          'voice ${model.voiceGuidanceEnabled}, '
          'turn guidance ${model.voiceGuidanceAvailable}');
      if (model.voiceGuidanceEnabled && model.voiceGuidanceAvailable) {
        final spokenMessage = offRouteSpokenMessage(
          english: english,
          automaticRerouting: automatic,
          firstAnnouncement: _offRouteAnnouncementCount == 0,
          missedTurn: missedTurn,
        );
        _offRouteAnnouncementCount++;
        unawaited(_speak(spokenMessage,
            english: english, kind: NavigationSpeechKind.status));
      }
      return true;
    });

    if (model.automaticReroutingEnabled && !_automaticReroutingSuspended) {
      _automaticRerouteTimer = Timer(timing.reroute, () {
        if (model.automaticReroutingEnabled &&
            !_gpsStationary &&
            _hasFreshNavigationFix &&
            (_automaticRerouteCommitted || _stillOffRoute(model))) {
          unawaited(_performAutomaticReroute(model));
        }
      });
    }
  }

  bool _healthyOnRetainedRoute(
    MapScreenViewModel model,
    latlong2.LatLng routePosition,
    Position gpsPosition,
  ) =>
      !_voiceGuidance.isOffRouteForRerouting(
        routePosition,
        horizontalAccuracyMeters: gpsPosition.accuracy,
      ) &&
      recoverableGuidanceStall(
            _voiceGuidance.display(routePosition,
                english: context.l10n.isEnglish),
            voiceGuidanceAvailable: model.voiceGuidanceAvailable,
            healthyMapProgress:
                _voiceGuidance.hasHealthyMapProgress(routePosition),
          ) ==
          null;

  /// The live navigation fix as route start, when fresh and precise enough.
  /// Otherwise routing falls back to its own one-shot location request.
  Position? get _navigationRouteStart {
    final position = _latestPosition;
    if (position == null ||
        !position.accuracy.isFinite ||
        position.accuracy > 30) return null;
    final age = DateTime.now().difference(position.timestamp);
    return age.isNegative || age > const Duration(seconds: 5) ? null : position;
  }

  bool get _hasFreshNavigationFix {
    final position = _latestPosition;
    return position != null &&
        position.accuracy.isFinite &&
        position.accuracy <= 50 &&
        DateTime.now().difference(position.timestamp) <=
            const Duration(seconds: 15);
  }

  bool _stillOffRoute(MapScreenViewModel model) {
    final position = _latestPosition;
    return mounted &&
        model.navigationActive &&
        position != null &&
        position.accuracy.isFinite &&
        position.accuracy <= 50 &&
        _hasFreshNavigationFix &&
        !_gpsStationary &&
        _voiceGuidance.isOffRouteForRerouting(
          latlong2.LatLng(position.latitude, position.longitude),
          horizontalAccuracyMeters: position.accuracy,
        );
  }

  /// Whether a due recalculation waits for a consistent position. A route
  /// computed from a lagging or jumping fix (under a bridge) starts beside
  /// the rider and is wrong. Waits at most [_maximumReroutePostponement];
  /// after [_reroutePostponementAnnouncementDelay] the rider hears why, once.
  bool _postponeRerouteForPosition(MapScreenViewModel model) {
    final now = _latestPosition?.timestamp ?? DateTime.now();
    if (_voiceGuidance.positionConsistent) {
      final since = _reroutePostponedSince;
      if (since != null) {
        log.i('Recalculation after ${now.difference(since).inSeconds} s '
            'waiting for a consistent position');
      }
      _reroutePostponedSince = null;
      return false;
    }
    final since = _reroutePostponedSince ??= now;
    final waited = now.difference(since);
    if (waited >= _maximumReroutePostponement) {
      log.i('Recalculation with an inconsistent position after '
          '${waited.inSeconds} s');
      _reroutePostponedSince = null;
      return false;
    }
    if (waited == Duration.zero) {
      log.i('Recalculation waits for a consistent position: '
          '${_voiceGuidance.guidanceDiagnostics}');
    }
    final english = context.l10n.isEnglish;
    _setReroutingDisplay(english
        ? 'Position imprecise - new route follows'
        : 'Position ungenau - Neuberechnung folgt');
    if (!_reroutePostponementAnnounced &&
        waited >= _reroutePostponementAnnouncementDelay &&
        model.navigationStarted &&
        model.voiceGuidanceEnabled) {
      _reroutePostponementAnnounced = true;
      unawaited(_speak(
          english
              ? 'Position imprecise. New route follows shortly.'
              : 'Position ungenau. Neue Route folgt gleich.',
          english: english,
          kind: NavigationSpeechKind.status));
    }
    return true;
  }

  /// Three consecutive recalculations were not followed: stop nagging. The
  /// map shows the pause; it is spoken only once per pause.
  void _announceReroutingPaused(MapScreenViewModel model) {
    final english = context.l10n.isEnglish;
    _setReroutingDisplay(english
        ? 'Recalculation paused - follow map'
        : 'Neuberechnung pausiert - Karte beachten');
    if (_reroutingPauseAnnounced) return;
    _reroutingPauseAnnounced = true;
    if (model.navigationStarted && model.voiceGuidanceEnabled) {
      unawaited(_speak(
          english
              ? 'Automatic recalculation paused.'
              : 'Automatische Neuberechnung pausiert.',
          english: english,
          kind: NavigationSpeechKind.status));
    }
  }

  void _announceNavigationStatus(MapScreenViewModel model, String message) {
    _setReroutingDisplay(message);
    if (model.navigationStarted && model.voiceGuidanceEnabled) {
      unawaited(_speak(message,
          english: context.l10n.isEnglish, kind: NavigationSpeechKind.status));
    }
  }

  Future<void> _performAutomaticReroute(MapScreenViewModel model) async {
    if (_automaticRerouteInFlight ||
        !model.navigationActive ||
        _voiceGuidance.inBigJunction ||
        _voiceGuidance.finalDestinationReached ||
        !model.automaticReroutingEnabled ||
        !_hasFreshNavigationFix ||
        _gpsStationary) return;
    if (_consecutiveAutomaticReroutes >= _maximumConsecutiveReroutes) {
      _automaticReroutingSuspended = true;
      _voiceSignalTimer?.cancel();
      _announceReroutingPaused(model);
      return;
    }
    if (_postponeRerouteForPosition(model)) return;
    _automaticRerouteInFlight = true;
    _preserveNavigationZoom = false;
    _automaticRerouteCommitted = true;
    _automaticRerouteRetryAt = null;
    _offRouteDisplayTimer?.cancel();
    _offRouteAnnouncement.cancel();
    _automaticRerouteTimer?.cancel();
    final generation = ++_automaticRerouteGeneration;
    final destination = model.destination;
    _consecutiveAutomaticReroutes++;
    _onRouteDistanceSinceReroute = 0;
    _lastOnRoutePosition = null;
    _onRouteSinceReroute = null;
    // Keep recalculation visible without another spoken status announcement.
    // The regular route-left warnings and the resumed maneuver suffice.
    _setReroutingDisplay(
      context.l10n.isEnglish
          ? 'Recalculating route...'
          : 'Route wird neu berechnet...',
    );
    final start = _navigationRouteStart;
    final result = await model.recalculateRoute(
        startPosition: start,
        urgent: true,
        startHeading: rerouteStartHeading(
            navigationFixStart: start != null,
            directionConfirmed: _navigationMotion.directionConfirmed,
            bearing: _navigationMotion.bearingAt(DateTime.now())));
    if (!mounted ||
        generation != _automaticRerouteGeneration ||
        !model.navigationStarted ||
        model.destination != destination) return;
    _automaticRerouteInFlight = false;
    if (result == RouteRecalculation.superseded) {
      // A newer manual plan/variant superseded this request.
      _cancelAutomaticRerouting(resetAttempts: false);
      return;
    }
    if (result == RouteRecalculation.failed) {
      // The previous route remains active. Guidance resumes on it when the
      // rider returns; otherwise the retry below recalculates again.
      _automaticRerouteRetryAt = DateTime.now().add(_automaticRerouteDelay);
      _announceNavigationStatus(
        model,
        context.l10n.isEnglish
            ? 'Recalculation failed. Will retry later.'
            : 'Neuberechnung fehlgeschlagen. Neuer Versuch später.',
      );
    } else {
      final position = _latestPosition;
      // This is the same ride, not a new navigation start. Reapplying the
      // 25 metre gate would hide an immediate turn-around on the new route.
      _initialGuidanceAnnouncementPending = true;
      _firstInstructionGate.start(position?.timestamp ?? DateTime.now());
      _cancelAutomaticRerouting(resetAttempts: false);
      unawaited(_restoreNavigationZoom(model));
      if (position != null) {
        _refreshVoiceGuidance(model, position);
      }
    }
    if (_consecutiveAutomaticReroutes >= _maximumConsecutiveReroutes) {
      // The third route still gets its directions. Only when it is left as
      // well does the pause notice follow, once (see _announceReroutingPaused).
      _automaticReroutingSuspended = true;
      _voiceSignalTimer?.cancel();
      _automaticRerouteRetryAt = null;
      log.i('Automatic recalculation paused after '
          '$_consecutiveAutomaticReroutes consecutive recalculations');
    }
    _offRouteEpisodeActive = false;
    _automaticRerouteCommitted = false;
  }

  void _recordOnRouteProgress(latlong2.LatLng position) {
    final previous = _lastOnRoutePosition;
    _lastOnRoutePosition = position;
    if (_consecutiveAutomaticReroutes == 0) return;
    _onRouteSinceReroute ??= DateTime.now();
    if (previous == null) return;

    final step = Geolocator.distanceBetween(
      previous.latitude,
      previous.longitude,
      position.latitude,
      position.longitude,
    );
    // Ignore implausible GPS jumps; they must not make separate reroutes look
    // independent without confirmed on-route riding.
    if (!step.isFinite || step <= 0 || step > _maximumOnRouteProgressStep) {
      return;
    }
    _onRouteDistanceSinceReroute += step;
    final continuouslyOnRoute = DateTime.now().difference(
      _onRouteSinceReroute!,
    );
    final recoveredByDistance =
        _onRouteDistanceSinceReroute >= _onRouteDistanceToResetReroutes;
    final recoveredByTime = continuouslyOnRoute >=
            _onRouteDurationToResetReroutes &&
        _onRouteDistanceSinceReroute >= _minimumOnRouteDistanceForTimedReset;
    if (!recoveredByDistance && !recoveredByTime) {
      return;
    }

    _automaticReroutingSuspended = false;
    _reroutingPauseAnnounced = false;
    _consecutiveAutomaticReroutes = 0;
    _onRouteDistanceSinceReroute = 0;
    _onRouteSinceReroute = null;
  }

  void _setReroutingDisplay(String text) {
    if (!mounted || _reroutingDisplay?.text == text) return;
    setState(() {
      _reroutingDisplay = VoiceGuidanceDisplay(
        text: text,
        type: 'notification',
      );
      _nextManeuver = _reroutingDisplay;
    });
  }

  void _cancelAutomaticRerouting({bool resetAttempts = true}) {
    _automaticRerouteGeneration++;
    _reroutePostponedSince = null;
    _reroutePostponementAnnounced = false;
    _automaticRerouteInFlight = false;
    _automaticRerouteRetryAt = null;
    _offRouteDisplayTimer?.cancel();
    _offRouteAnnouncement.cancel();
    _automaticRerouteTimer?.cancel();
    _offRouteDisplayTimer = null;
    _automaticRerouteTimer = null;
    _offRouteEpisodeActive = false;
    _automaticRerouteCommitted = false;
    if (resetAttempts) {
      _automaticReroutingSuspended = false;
      _reroutingPauseAnnounced = false;
      _consecutiveAutomaticReroutes = 0;
      _offRouteAnnouncementCount = 0;
      _onRouteDistanceSinceReroute = 0;
      _lastOnRoutePosition = null;
      _onRouteSinceReroute = null;
    }
    _reroutingDisplay = null;
  }

  Future<void> _zoomOutAfterMissingDirections() async {
    final controller = _mapController;
    if (!mounted ||
        controller == null ||
        _preserveNavigationZoom ||
        _navigationCameraFollow.interacting) return;
    try {
      // Always use the same overview. Subtracting from the current zoom here
      // would zoom farther out after every repeated rerouting attempt.
      await _scheduleCameraUpdate(CameraUpdate.zoomTo(_offRouteZoom));
    } catch (error, stackTrace) {
      log.d(
        'Zooming out after missing directions skipped while map is updating',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _restoreNavigationZoom(MapScreenViewModel model) async {
    if (!model.navigationStarted ||
        model.locationState != LocationState.FOLLOW_AND_ROTATE_MAP) {
      return;
    }
    _navigationTiltGesture = false;
    model.resetNavigationPerspective();
    await _scheduleCameraUpdate(CameraUpdate.zoomTo(_navigationStartZoom),
        animated: false);
  }

  void _offerInitialRatingsReload(MapScreenViewModel model) {
    final messenger = scaffoldMessengerKey.currentState;
    if (messenger == null) return;
    final strings = context.l10n;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 12),
          content: Text(
            model.hasRatings
                ? (strings.isEnglish
                    ? 'Online ratings could not be updated. Local ratings remain available.'
                    : 'Online-Bewertungen konnten nicht aktualisiert werden. Lokale Bewertungen sind verfügbar.')
                : (strings.isEnglish
                    ? 'Ratings could not be loaded.'
                    : 'Bewertungen konnten nicht geladen werden.'),
          ),
          action: SnackBarAction(
            label: strings.reloadNetwork,
            onPressed: () {
              unawaited(_reloadRadnetzAfterInitialFailure(model));
            },
          ),
        ),
      );
  }

  Future<void> _reloadRadnetzAfterInitialFailure(
    MapScreenViewModel model,
  ) async {
    final updated = await _reloadMapData(model);
    if (!mounted) return;
    final strings = context.l10n;
    scaffoldMessengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            updated ? strings.mapUpdated : strings.mapUpdateFailed,
          ),
        ),
      );
  }

  Future<bool> _reloadMapData(MapScreenViewModel model) async {
    final radnetzReload = model.reloadRadnetz();
    await _reloadDrinkingWaterPois();
    await _reloadPublicToilets();
    await _reloadRepairStations();
    return radnetzReload;
  }

  Future<void> _startNavigation(
    MapScreenViewModel model, {
    bool announceStartPreview = true,
  }) async {
    if (model.navigationStartPending) return;
    final wasNavigating = model.navigationStarted;
    _navigationRemaining.clear();
    _appReviewPrompt.cancel();
    // Reserve the existing start request synchronously, before any style await,
    // so a double tap cannot start two announcement/camera sequences.
    final navigationStart = model.startNavigation();
    // Finish applying the selected local style before starting guidance. A later
    // selection supersedes an earlier load; navigation never changes the choice.
    while (_mapStyleFuture != null) {
      final loading = _mapStyleFuture;
      await loading;
      if (!mounted) return;
      if (identical(loading, _mapStyleFuture)) break;
    }
    final started = await navigationStart;
    if (!mounted || !started) return;
    // Switch to background-capable tracking (Android foreground service with
    // wake lock, iOS background updates) before anything below waits for a
    // camera animation, a dialog or a rendered frame. A rider who locks the
    // phone right after Start renders no frames; without this, tracking stayed
    // in foreground mode and the OS delayed fixes and speech after a while.
    unawaited(_updateLocationStream(model));
    _navigationMotion.reset();
    _navigationCameraFollow.reset();
    _preserveNavigationZoom = false;
    _navigationTiltGesture = false;
    _resetStalledGuidanceRecovery();
    final initialPosition = _latestPosition;
    if (wasNavigating) {
      _navigationStartGate.release();
    } else {
      _navigationStartGate.reset(
        initialPosition == null ||
                !initialPosition.latitude.isFinite ||
                !initialPosition.longitude.isFinite
            ? null
            : latlong2.LatLng(
                initialPosition.latitude,
                initialPosition.longitude,
              ),
      );
    }
    _initialGuidanceAnnouncementPending = true;
    final previewAnnounced =
        announceStartPreview && _announceNavigationStartPreview(model);
    await resetNavigationCamera(model, initialPosition: initialPosition);
    if (!mounted) return;
    _armVoiceSignalWarning(model);
    await _requestNavigationNotificationPermission(model);
    if (!mounted) return;
    // A newly granted notification permission can enable speech on first use.
    if (announceStartPreview && !previewAnnounced) {
      _announceNavigationStartPreview(model);
    }
    final position = _latestPosition;
    if (position != null) {
      _refreshVoiceGuidance(model, position);
    }

    // Let MapLibreMap rebuild with myLocationEnabled and GPS tracking before
    // applying the same mode directly through the platform controller.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await _applyNativeLocationTracking(model);
    await _updateLocationStream(model);
  }

  @visibleForTesting
  Future<void> resetNavigationCamera(MapScreenViewModel model,
      {Position? initialPosition}) async {
    if (initialPosition != null &&
        initialPosition.latitude.isFinite &&
        initialPosition.longitude.isFinite &&
        initialPosition.accuracy.isFinite &&
        initialPosition.accuracy <= 50) {
      final headingAvailable = _hasReliableMovementHeading(initialPosition);
      await _scheduleCameraUpdate(
        CameraUpdate.newCameraPosition(
          navigationCameraPosition(
            model,
            target: LatLng(
              initialPosition.latitude,
              initialPosition.longitude,
            ),
            zoom: _navigationStartZoom,
            bearing: headingAvailable ? initialPosition.heading : 0,
          ),
        ),
        animated: false,
      );
    } else {
      await _scheduleCameraUpdate(
        CameraUpdate.zoomTo(_navigationStartZoom),
        animated: false,
      );
    }
  }

  Future<void> _openRoutePlanner(
    MapScreenViewModel model, {
    RoutePlannerMapSelection? initialPlan,
  }) async {
    _appReviewPrompt.cancel();
    if (!mounted) return;
    if (initialPlan == null) {
      _pendingRouteMapSelection = null;
    }
    final selection = await showRoutePlannerSheet(
      context,
      model: model,
      searchCenter: _latestPosition == null
          ? null
          : latlong2.LatLng(
              _latestPosition!.latitude,
              _latestPosition!.longitude,
            ),
      initialPlan: initialPlan,
    );
    if (!mounted || selection == null) return;

    // Point selection holds only the camera; guidance remains active.
    _stopFollowingForMapInspection(model);
    setState(() => _pendingRouteMapSelection = selection);
    final pointName = switch (selection.type) {
      RoutePlannerPointType.start =>
        context.l10n.isEnglish ? 'start' : 'Startpunkt',
      RoutePlannerPointType.stop =>
        context.l10n.isEnglish ? 'intermediate stop' : 'Zwischenziel',
      RoutePlannerPointType.destination =>
        context.l10n.isEnglish ? 'destination' : 'Ziel',
    };
    scaffoldMessengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(
          context.l10n.isEnglish
              ? 'Touch and hold the $pointName on the map.'
              : '$pointName auf der Karte lange antippen.',
        ),
      ),
    );
  }

  Future<void> _handleMapPlaceSelection(
    MapScreenViewModel model,
    latlong2.LatLng position,
  ) async {
    // MapLibre invokes this from a platform callback. Defer route changes until
    // Flutter has finished the current frame before mounting a dialog.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;

    final pendingSelection = _pendingRouteMapSelection;
    _nameNextMapSelection = false;

    var enteredName = '';
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final canSave = enteredName.trim().isNotEmpty;
          return AlertDialog(
            title: Text(
              context.l10n.isEnglish ? 'Name this place' : 'Punkt benennen',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            content: TextField(
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: context.l10n.isEnglish
                    ? 'e.g. hotel or station'
                    : 'z. B. Hotel oder Bahnhof',
              ),
              onChanged: (value) {
                setDialogState(() => enteredName = value);
              },
              onSubmitted: (value) {
                if (value.trim().isNotEmpty) {
                  Navigator.pop(dialogContext, value);
                }
              },
            ),
            actions: [
              OutlinedButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(
                  context.l10n.isEnglish ? 'Skip' : 'Überspringen',
                ),
              ),
              FilledButton(
                onPressed: canSave
                    ? () => Navigator.pop(dialogContext, enteredName)
                    : null,
                child: Text(
                  context.l10n.isEnglish ? 'Save' : 'Speichern',
                ),
              ),
            ],
          );
        },
      ),
    );
    // Let the dialog route and its inherited dependencies deactivate fully
    // before opening the route planner again.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;

    final trimmedName = name?.trim();
    final place = Place(
      trimmedName == null || trimmedName.isEmpty ? null : trimmedName,
      position,
    );
    if (place.displayName != null) {
      try {
        await recentSearchesRepo.add(place);
      } catch (error, stackTrace) {
        log.w(
          'Saving map-selected place failed',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    if (!mounted) return;

    if (pendingSelection == null) {
      model.setDestination(place);
      return;
    }
    setState(() => _pendingRouteMapSelection = null);
    await _openRoutePlanner(
      model,
      initialPlan: pendingSelection.withSelectedPlace(place),
    );
  }

  Future<void> _handleMapLongPress(
    MapScreenViewModel model,
    Point<double> screenPoint,
    latlong2.LatLng position,
  ) async {
    final endpointMove = _pendingRouteEndpointMove;
    if (endpointMove != null) {
      setState(() => _pendingRouteEndpointMove = null);
      scaffoldMessengerKey.currentState?.hideCurrentSnackBar();
      final destination = model.destination;
      if (destination == null) return;
      final place = Place(null, position);
      model.setRoutePlan(
        start:
            endpointMove == _RouteEndpointMove.start ? place : model.routeStart,
        stops: List<Place>.of(model.waypoints),
        destination: endpointMove == _RouteEndpointMove.destination
            ? place
            : destination,
      );
      return;
    }

    // Explicit map-selection flows already tell the user which point to pick.
    if (_nameNextMapSelection || _pendingRouteMapSelection != null) {
      await _handleMapPlaceSelection(model, position);
      return;
    }

    final details = await _streetDetailsAt(screenPoint);
    final poiDetails = await _poiDetailsAt(screenPoint);
    // Every other way the Radkarte colours has details too (#324).
    final ratedWay = details == null && poiDetails == null
        ? await _ratedWayAt(screenPoint, position)
        : null;
    final endpoint = await _routeEndpointAt(model, screenPoint);
    if (!mounted) return;
    final action = await _showLongPressActions(
      model,
      screenPoint,
      details,
      poiDetails != null || ratedWay != null,
      endpoint,
    );
    if (!mounted || action == null) return;

    switch (action) {
      case MapLongPressAction.showDetails:
        if (poiDetails != null) {
          _showPoiDetails(model, poiDetails, position);
        } else if (details != null) {
          model.onTap(details);
        } else if (ratedWay != null) {
          _showRatedWayDetails(model, ratedWay, position);
        }
        return;
      case MapLongPressAction.startRoute:
        if (poiDetails?.type == PoiType.secretTip &&
            poiDetails?.location != null) {
          await model.previewDetailDestination(
            Place(poiDetails!.title, poiDetails.location!),
          );
          return;
        }
        if (poiDetails == null && details != null) {
          await model.previewDetailDestination(Place(details.name, position));
          return;
        }
        await model.setDestinationAndCalculateRoute(
          Place(null, position),
        );
        return;
      case MapLongPressAction.addWaypoint:
        model.setRoutePlan(
          start: model.routeStart,
          stops: [...model.waypoints, Place(null, position)],
          destination: model.destination!,
        );
        scaffoldMessengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.isEnglish
                  ? 'Intermediate stop added.'
                  : 'Zwischenziel hinzugefügt.',
            ),
          ),
        );
        return;
      case MapLongPressAction.moveStart:
        _beginEndpointMove(_RouteEndpointMove.start);
        return;
      case MapLongPressAction.moveDestination:
        _beginEndpointMove(_RouteEndpointMove.destination);
        return;
    }
  }

  void _beginEndpointMove(_RouteEndpointMove endpoint) {
    setState(() => _pendingRouteEndpointMove = endpoint);
    // Stays visible because of its action until the point is picked.
    scaffoldMessengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(
          endpoint == _RouteEndpointMove.start
              ? (context.l10n.isEnglish
                  ? 'Touch and hold the new starting point.'
                  : 'Neuen Startpunkt lange antippen.')
              : (context.l10n.isEnglish
                  ? 'Touch and hold the new destination.'
                  : 'Neues Ziel lange antippen.'),
        ),
        action: SnackBarAction(
          label: context.l10n.tr('Abbrechen'),
          onPressed: () {
            if (mounted) setState(() => _pendingRouteEndpointMove = null);
          },
        ),
      ),
    );
  }

  Future<MapLongPressAction?> _showLongPressActions(
    MapScreenViewModel model,
    Point<double> screenPoint,
    StreetDetails? details,
    bool hasOtherDetails,
    _RouteEndpointMove? endpoint,
  ) async {
    if (!mounted) return null;
    final mapBox = _mapLibreViewKey.currentContext?.findRenderObject();
    final overlayState = Overlay.of(context, rootOverlay: true);
    final overlay = overlayState.context.findRenderObject();
    if (mapBox is! RenderBox || overlay is! RenderBox) return null;
    // MapLibre reports logical pixels on every platform (since maplibre_gl
    // 0.28), matching Flutter's overlay coordinates.
    final logicalPoint = Offset(screenPoint.x, screenPoint.y);
    final boundedPoint = Offset(
      logicalPoint.dx.clamp(0.0, mapBox.size.width),
      logicalPoint.dy.clamp(0.0, mapBox.size.height),
    );
    final globalPoint = mapBox.localToGlobal(boundedPoint);
    final overlayPoint = overlay.globalToLocal(globalPoint);
    return showMapLongPressActionOverlay(
      context,
      anchor: overlayPoint,
      overlaySize: overlay.size,
      streetDetails: details,
      hasOtherDetails: hasOtherDetails,
      canAddWaypoint: !model.navigationStarted &&
          model.route.state != MapRouteState.NO_ROUTE &&
          model.destination != null,
      canMoveStart: endpoint == _RouteEndpointMove.start,
      canMoveDestination: endpoint == _RouteEndpointMove.destination,
    );
  }

  Future<_RouteEndpointMove?> _routeEndpointAt(
    MapScreenViewModel model,
    Point<double> pressedPoint,
  ) async {
    final controller = _mapController;
    final route = model.route.route;
    if (controller == null ||
        model.navigationStarted ||
        model.destination == null) {
      return null;
    }

    try {
      Future<bool> isNear(latlong2.LatLng location) async {
        final point = await controller.toScreenLocation(
          LatLng(location.latitude, location.longitude),
        );
        final dx = point.x - pressedPoint.x;
        final dy = point.y - pressedPoint.y;
        return sqrt(dx * dx + dy * dy) <= 82;
      }

      if (await isNear(model.destination!.latLng)) {
        return _RouteEndpointMove.destination;
      }
      final start = model.routeStart?.latLng ??
          (route != null && route.points.isNotEmpty
              ? route.points.first
              : _displayedRouteStartPoint);
      if (start == null) return null;
      return await isNear(start) ? _RouteEndpointMove.start : null;
    } catch (error, stackTrace) {
      log.d(
        'Checking a long press against route endpoints failed',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<StreetDetails?> _streetDetailsAt(Point<double> screenPoint) async {
    final controller = _mapController;
    if (controller == null || !_networkGeoJsonReady) return null;
    try {
      final features = await controller.queryRenderedFeatures(
        screenPoint,
        const [_kNetworkLayerHitRadlId, _kNetworkLayerHitGesamtId],
        null,
      );
      for (final feature in features) {
        if (feature is! Map) continue;
        final id = feature['id'];
        final details = mapViewModel.streetDetailsForFeatureId(id) ??
            _streetDetailsForNetworkFeatureId(id);
        if (details != null) return details;
      }
    } catch (error, stackTrace) {
      log.d(
        'Querying a long-pressed network feature failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return null;
  }

  Future<PoiDetails?> _poiDetailsAt(Point<double> screenPoint) async {
    final controller = _mapController;
    if (controller == null ||
        (!_drinkingWaterGeoJsonReady &&
            !_publicToiletsGeoJsonReady &&
            !_repairStationsGeoJsonReady &&
            !_examplePlacesGeoJsonReady &&
            !_secretTipsGeoJsonReady)) {
      return null;
    }
    try {
      final layers = <String>[
        if (_secretTipsGeoJsonReady) _kSecretTipsLayerId,
        if (_drinkingWaterGeoJsonReady) _kDrinkingWaterLayerId,
        if (_publicToiletsGeoJsonReady) _kPublicToiletsLayerId,
        if (_repairStationsGeoJsonReady) _kRepairStationsLayerId,
        if (_examplePlacesGeoJsonReady) _kExamplePlacesLayerId,
        if (_examplePlacesGeoJsonReady) _kExamplePlacesLabelLayerId,
      ];
      final features = await controller.queryRenderedFeatures(
        screenPoint,
        layers,
        null,
      );
      for (final feature in features) {
        if (feature is Map && feature['properties'] is Map) {
          return PoiDetails.fromGeoJsonFeature(feature);
        }
      }
    } catch (error, stackTrace) {
      log.d(
        'Querying a long-pressed POI failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return null;
  }

  /// Rating lines are thin: a finger-sized box around the press, nearest line.
  static const _kRatedWayHitRadius = 12.0;

  Future<RatedWay?> _ratedWayAt(
    Point<double> screenPoint,
    latlong2.LatLng position,
  ) async {
    final controller = _mapController;
    if (controller == null ||
        _renderedMapBackground != MapBackground.cyclingRating) {
      return null;
    }
    try {
      final features = await controller.queryRenderedFeaturesInRect(
        Rect.fromCenter(
          center: Offset(screenPoint.x, screenPoint.y),
          width: 2 * _kRatedWayHitRadius,
          height: 2 * _kRatedWayHitRadius,
        ),
        const [
          kRadlNaviRatingComfortLayerId,
          kRadlNaviRatingAcceptableLayerId,
          kRadlNaviRatingStressLayerId,
          kRadlNaviRatingGapLayerId,
          kCyclingRatingComfortLayerId,
          kCyclingRatingAcceptableLayerId,
          kCyclingRatingStressLayerId,
        ],
        null,
      );
      final nearest =
          nearestLineFeature(features, position.latitude, position.longitude);
      return nearest == null ? null : RatedWay.fromFeature(nearest);
    } catch (error, stackTrace) {
      log.d(
        'Querying a long-pressed rated way failed',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  void _showRatedWayDetails(
    MapScreenViewModel model,
    RatedWay way,
    latlong2.LatLng position,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (sheetContext) => RatedWayDetailsSheet(
        way: way,
        // The pressed point on the way, as "Route hierhin" in the menu.
        onRouteHere: () {
          Navigator.pop(sheetContext);
          unawaited(
            model.setDestinationAndCalculateRoute(Place(null, position)),
          );
        },
      ),
    );
  }

  void _showPoiDetails(
    MapScreenViewModel model,
    PoiDetails details,
    latlong2.LatLng position,
  ) {
    final tip = details.type == PoiType.secretTip
        ? model.secretTipForId(details.tags['munichways_id'])
        : null;
    void routeHere(BuildContext sheetContext) {
      Navigator.pop(sheetContext);
      if (details.type == PoiType.secretTip) {
        unawaited(model.previewDetailDestination(Place(
          tip?.details.name ?? details.title,
          tip?.location ?? details.location ?? position,
        )));
      } else {
        unawaited(
            _startRouteToPoi(model, details, details.location ?? position));
      }
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (sheetContext) => tip != null
          ? StreetDetailsSheet(
              details: tip.details, onRouteHere: () => routeHere(sheetContext))
          : PoiDetailsSheet(
              details: details, onRouteHere: () => routeHere(sheetContext)),
    );
  }

  Future<void> _startRouteToPoi(
    MapScreenViewModel model,
    PoiDetails details,
    latlong2.LatLng position,
  ) async {
    final routeReady = await model.setDestinationAndCalculateRoute(
      Place(
        details.title.isEmpty
            ? switch (details.type) {
                PoiType.drinkingWater => context.l10n.isEnglish
                    ? 'Drinking water fountain'
                    : 'Trinkwasserbrunnen',
                PoiType.publicToilet => context.l10n.isEnglish
                    ? 'Public toilet'
                    : 'Öffentliche Toilette',
                PoiType.bicycleRepairStation => context.l10n.isEnglish
                    ? 'Bicycle repair station'
                    : 'Fahrrad-Servicestation',
                PoiType.secretTip =>
                  context.l10n.isEnglish ? 'Hidden gem' : 'Geheimtipp',
                PoiType.place => context.l10n.isEnglish ? 'Place' : 'Ort',
              }
            : details.title,
        position,
      ),
    );
    if (!mounted || !routeReady) return;
    await _startNavigation(model);
  }

  Future<void> _requestNavigationNotificationPermission(
    MapScreenViewModel model,
  ) async {
    final route = model.route.route;
    await _notificationPermission.request(
      isCurrent: () =>
          mounted &&
          model.navigationStarted &&
          identical(model.route.route, route),
      onGranted: () {
        model.setVoiceGuidanceEnabled(true);
        _armVoiceSignalWarning(model);
      },
      explain: () async {
        return await showDialog<bool>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: Text(
                  context.l10n.isEnglish
                      ? 'Allow navigation notifications?'
                      : 'Navigations-Mitteilungen erlauben?',
                ),
                content: Text(
                  context.l10n.isEnglish
                      ? 'So spoken directions continue when the screen is off.'
                      : 'Damit Sprachansagen auch bei ausgeschaltetem Bildschirm '
                          'weiterlaufen.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: Text(
                      context.l10n.isEnglish ? 'Not now' : 'Nicht jetzt',
                    ),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: Text(
                      context.l10n.isEnglish ? 'Continue' : 'Weiter',
                    ),
                  ),
                ],
              ),
            ) ??
            false;
      },
    );
  }

  void _armVoiceSignalWarning(MapScreenViewModel model) {
    _voiceSignalTimer?.cancel();
    if (_automaticReroutingSuspended ||
        !model.navigationActive ||
        !model.voiceGuidanceEnabled ||
        !model.voiceGuidanceAvailable) {
      return;
    }
    _voiceSignalTimer = Timer(_voiceSignalWarningDelay, () {
      if (!mounted ||
          !model.navigationActive ||
          !model.voiceGuidanceEnabled ||
          !model.voiceGuidanceAvailable) {
        return;
      }
      _mapRenderDiagnostics.record('GPS signal warning');
      final latest = _latestPosition;
      final english = context.l10n.isEnglish;
      final message = gpsSignalWarning(
          english: english,
          lastFixAge: latest == null
              ? null
              : DateTime.now().difference(latest.timestamp),
          lastFixAccuracy: latest?.accuracy);
      log.i('GPS signal warning: $message');
      // Cleared by the next usable fix, see _refreshVoiceGuidance.
      _setReroutingDisplay(message);
      _gpsWarningDisplay = _reroutingDisplay;
      unawaited(_zoomOutAfterMissingDirections());
      unawaited(
          _speak(message, english: english, kind: NavigationSpeechKind.status));
    });
  }

  Future<void> _refreshRouteAndResumeNavigation(
      MapScreenViewModel model) async {
    // A manual recalculation resumes a temporary safety pause. It must not
    // override a setting that the user deliberately switched off.
    _cancelAutomaticRerouting();
    final routeUpdated = await model.refreshRoute(
        startPosition: model.navigationStarted ? _navigationRouteStart : null);
    if (!mounted || !routeUpdated) return;
    // A successful refresh resumes navigation exactly like the Start action:
    // navigation zoom, location tracking and direction-based map rotation.
    // The route-start preview belongs only to a fresh start, not a refresh.
    await _startNavigation(model, announceStartPreview: false);
  }

  Future<void> _primeLocationOnStart(
    MapScreenViewModel model, {
    bool permissionCheck = true,
  }) async {
    await model.onPressLocationBtn(
      permissionCheck: permissionCheck,
      followLocation: false,
    );
    if (!mounted) return;
    await _applyNativeLocationTracking(model);
    if (model.locationState != LocationState.NOT_AVAILABLE) {
      try {
        final cachedPosition = await Geolocator.getLastKnownPosition();
        if (mounted &&
            cachedPosition != null &&
            isFreshCachedPosition(cachedPosition.timestamp, DateTime.now()) &&
            isUsableMapPosition(
              latitude: cachedPosition.latitude,
              longitude: cachedPosition.longitude,
              accuracy: cachedPosition.accuracy,
            )) {
          setState(() => _latestPosition = cachedPosition);
          unawaited(_updateNearbyPoiAvailability(cachedPosition));
          _pendingPosition = cachedPosition;
          context.read<AppThemeController>().updateLocation(
                cachedPosition.latitude,
                cachedPosition.longitude,
              );
          unawaited(_drainLocationUpdates(model));
        }
      } catch (error, stackTrace) {
        log.d(
          'Reading cached startup location failed',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    if (!mounted) return;
    await _updateLocationStream(model);
  }

  Future<void> _updateNearbyPoiAvailability(Position position) async {
    final generation = ++_nearbyCoverageCheckGeneration;
    try {
      final withinCoverage = await _nearbyPoiCoverage.contains(
        latlong2.LatLng(position.latitude, position.longitude),
      );
      if (!mounted || generation != _nearbyCoverageCheckGeneration) return;
      if (_showNearbyPois != withinCoverage) {
        setState(() => _showNearbyPois = withinCoverage);
      }
    } catch (error, stackTrace) {
      log.w(
        'Checking nearby-POI coverage failed',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted || generation != _nearbyCoverageCheckGeneration) return;
      if (_showNearbyPois) setState(() => _showNearbyPois = false);
    }
  }

  Future<void> _refreshLocationOnResume(MapScreenViewModel model) async {
    if (model.locationState == LocationState.NOT_AVAILABLE) return;
    // Decide before the one-shot request below: a navigation stream that went
    // silent in the background (location switched off) must be rebuilt.
    final restart = model.navigationStarted &&
        _locationStreamSilent(const Duration(seconds: 5));
    await model.refreshCurrentLocationFix();
    if (!mounted) return;
    await _applyNativeLocationTracking(model);
    if (restart) log.i('Location stream silent on resume; restarting');
    await _updateLocationStream(model, restart: restart);
  }

  bool _isValidCoordinate(double latitude, double longitude) {
    if (!latitude.isFinite || !longitude.isFinite) return false;
    if (latitude < -90 || latitude > 90) return false;
    if (longitude < -180 || longitude > 180) return false;
    return true;
  }

  double _safeZoom(double? zoom) {
    if (zoom == null || !zoom.isFinite) return 15;
    return zoom.clamp(3, 22);
  }

  Future<void> _persistCameraPosition() async {
    if (!_cameraReady || !mounted) return;
    try {
      final position = await _mapRenderDiagnostics.track(
          'read camera', () async => _mapController?.queryCameraPosition());
      if (position == null ||
          !_isValidCoordinate(
            position.target.latitude,
            position.target.longitude,
          ) ||
          !position.zoom.isFinite ||
          !position.bearing.isFinite) {
        return;
      }
      _savedInitialCamera = position;
      await settingsStore.saveMapCamera(
        latitude: position.target.latitude,
        longitude: position.target.longitude,
        zoom: _safeZoom(position.zoom),
        bearing: position.bearing,
      );
    } catch (error, stackTrace) {
      log.w(
        'Saving map camera failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  void _scheduleCameraPersistence() {
    _cameraSaveTimer?.cancel();
    // The following camera settles every few seconds during navigation; each
    // save rewrites the whole settings file. Leaving the app still saves it.
    if (mapViewModel.navigationStarted) return;
    _cameraSaveTimer = Timer(const Duration(seconds: 2), () {
      unawaited(_persistCameraPosition());
    });
  }

  Future<void> _activateCameraAfterStyle(MapScreenViewModel model) async {
    await WidgetsBinding.instance.endOfFrame;
    // Give the native platform view one layout pass after Flutter's frame.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (!mounted || !_styleLoaded || _cameraReady) return;

    final renderObject = _mapLibreViewKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox ||
        !renderObject.hasSize ||
        renderObject.size.isEmpty) {
      return;
    }
    _activateCamera(model);
  }

  void _activateCamera(MapScreenViewModel model) {
    if (!mounted || !_styleLoaded || _cameraReady) return;
    _cameraReady = true;
    unawaited(_flushPendingCameraUpdate());
    _scheduleCameraPerspective(model);
    final position = _latestPosition;
    if (position != null) {
      _pendingPosition = position;
      unawaited(_drainLocationUpdates(model));
    }
  }

  /// Defers camera operations until MapLibre has completed its first native
  /// render. Calling `animateCamera` earlier can abort MapLibre iOS inside
  /// `TransformState::constrainCameraAndZoomToBounds`.
  Future<void> _scheduleCameraUpdate(CameraUpdate update,
      {bool animated = true}) async {
    _pendingCameraUpdate = update;
    _pendingCameraAnimated = animated;
    await _flushPendingCameraUpdate();
  }

  void _scheduleCameraPerspective(MapScreenViewModel model) {
    if (!mounted ||
        !_styleLoaded ||
        !_cameraReady ||
        _cameraPerspectiveSyncPending) return;
    final camera = _mapController?.cameraPosition;
    final tilt = navigationCameraTilt(model);
    if (camera == null ||
        tilt == null ||
        cameraTiltMatches(camera.tilt, tilt)) {
      return;
    }
    // Use the existing camera queue without replacing a pending zoom/overview.
    // Read navigation state again when executing, so a late start cannot undo
    // a pause or a map gesture.
    _cameraPerspectiveSyncPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_flushPendingCameraUpdate());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _flushPendingCameraUpdate() async {
    if (!mounted || !_styleLoaded || !_cameraReady || _cameraUpdateRunning) {
      return;
    }
    final controller = _mapController;
    final update = _pendingCameraUpdate;
    final animated = _pendingCameraAnimated;
    if (controller == null ||
        (update == null && !_cameraPerspectiveSyncPending)) return;
    if (update == null && _cameraAnimationPending) return;

    _pendingCameraUpdate = null;
    _cameraPerspectiveSyncPending = false;
    _cameraUpdateRunning = true;
    try {
      if (_appliedNavigationInsets != _navigationInsets) {
        final insets = _navigationInsets;
        await controller.updateContentInsets(insets, false);
        _appliedNavigationInsets = insets;
      }
      // Apply before a queued animation, never immediately after it: a tiltTo
      // would cancel the zoom/target animation before it reaches its
      // destination.
      // A full camera position already carries its intended tilt. Applying a
      // separate tilt first would snap the map before a north-up animation.
      final updateData = update?.toJson();
      if (updateData is! List || updateData.first != 'newCameraPosition') {
        await _applyCameraPerspective(controller);
      }
      if (!mounted || !identical(controller, _mapController)) return;
      // Avoid MapLibre's native easeTo path for the first iOS camera update.
      // This is the path confirmed by the TestFlight SIGABRT reports.
      if (update != null) {
        if (!animated || (Platform.isIOS && _firstCameraUpdate)) {
          await _mapRenderDiagnostics.track(
              'scheduled camera', () => controller.moveCamera(update));
        } else {
          _cameraAnimationPending = true;
          await _mapRenderDiagnostics.track(
              'scheduled camera', () => controller.animateCamera(update));
        }
        _firstCameraUpdate = false;
      }
    } catch (error, stackTrace) {
      _cameraAnimationPending = false;
      log.w(
        'Map camera update failed',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      _cameraUpdateRunning = false;
    }

    if (_pendingCameraUpdate != null ||
        (_cameraPerspectiveSyncPending && !_cameraAnimationPending)) {
      await _flushPendingCameraUpdate();
    }
  }

  Future<void> _applyCameraPerspective(MapLibreMapController controller) async {
    final tilt = navigationCameraTilt(mapViewModel);
    if (tilt == null ||
        cameraTiltMatches(controller.cameraPosition?.tilt, tilt)) {
      return;
    }
    try {
      await _mapRenderDiagnostics.track('camera perspective',
          () => controller.moveCamera(CameraUpdate.tiltTo(tilt)));
    } catch (error, stackTrace) {
      // An optional perspective failure must not discard a queued zoom or move.
      log.d('Map perspective update failed',
          error: error, stackTrace: stackTrace);
    }
  }

  double _sideControlsAdditionalBottomOffset(
    BuildContext context,
    MapScreenViewModel model,
  ) {
    final comfortSummaryOffset = showsRouteComfortSummary(model)
        ? routeComfortSummaryAdditionalBottomOffset
        : 0.0;
    // The navigation header always contains a guidance row. If there is no
    // maneuver, it shows a map-only fallback instead, with the same height.
    final desiredOffset = model.destination == null
        ? 160.0
        : model.navigationStarted
            ? 144.0
            : 128.0 + comfortSummaryOffset;
    if (MediaQuery.orientationOf(context) == Orientation.landscape) {
      // Landscape has much less vertical room. Capping the offset keeps zoom
      // and compass controls on-screen while the width-limited route panel
      // remains clear below them.
      return min(desiredOffset, 80.0 + comfortSummaryOffset);
    }
    if (model.destination != null && _navigationPanelHeight != null) {
      // The panel grows with access text, large fonts and expanded sections.
      // Position the entire control column above its actual top edge.
      return navigationPanelSideControlsOffset(_navigationPanelHeight!);
    }
    return desiredOffset;
  }

  LatLngBounds _boundsFor(List<latlong2.LatLng> points) {
    double minLat = points.first.latitude;
    double maxLat = points.first.latitude;
    double minLng = points.first.longitude;
    double maxLng = points.first.longitude;
    for (final p in points.skip(1)) {
      minLat = min(minLat, p.latitude);
      maxLat = max(maxLat, p.latitude);
      minLng = min(minLng, p.longitude);
      maxLng = max(maxLng, p.longitude);
    }
    return LatLngBounds(
      southwest: LatLng(minLat, minLng),
      northeast: LatLng(maxLat, maxLng),
    );
  }

  String _hexColor(Color c) {
    final r =
        (c.r * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final g =
        (c.g * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final b =
        (c.b * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    return '#$r$g$b';
  }

  void _scheduleOverlaySync(MapScreenViewModel model) {
    if (!_styleLoaded || _mapController == null || _overlaySyncScheduled)
      return;
    _overlaySyncRetryTimer?.cancel();
    _overlaySyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _overlaySyncScheduled = false;
      if (!mounted) return;
      unawaited(_syncOverlays(model));
    });
  }

  void _startRoutingCoverageLoad() {
    if (_routingCoverageLoadStarted) return;
    _routingCoverageLoadStarted = true;
    // region.json from RadlNavi (Bavaria since munichways-radlnavi #55).
    final region = RadlNaviRegion.shared;
    _routingRegionSubscription = region.updates.listen(_showRoutingRegion);
    region.featureCollection.then((geoJson) {
      if (!mounted || _routingCoverageGeoJson != null) return;
      _routingCoverageGeoJson = geoJson;
      _scheduleRoutingCoverageSync();
    }).catchError((Object error, StackTrace stackTrace) {
      log.w(
        'Loading RadlNavi routing boundary failed',
        error: error,
        stackTrace: stackTrace,
      );
    });
  }

  /// A newer RadlNavi region replaces the drawn boundary.
  void _showRoutingRegion(Map<String, dynamic> geoJson) {
    if (!mounted) return;
    _routingCoverageGeoJson = geoJson;
    final controller = _mapController;
    if (!_routingCoverageGeoJsonReady || controller == null) {
      _scheduleRoutingCoverageSync();
      return;
    }
    controller
        .setGeoJsonSource(_kRoutingCoverageSourceId, geoJson)
        .catchError((Object error, StackTrace stackTrace) {
      log.w('Updating RadlNavi routing boundary failed',
          error: error, stackTrace: stackTrace);
    });
  }

  void _scheduleRoutingCoverageSync() {
    if (!mounted ||
        !_styleLoaded ||
        _routingCoverageGeoJsonReady ||
        _routingCoverageSyncRunning ||
        _routingCoverageGeoJson == null ||
        _mapController == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_syncRoutingCoverage());
    });
  }

  Future<void> _syncRoutingCoverage() async {
    final controller = _mapController;
    final geoJson = _routingCoverageGeoJson;
    if (!_styleLoaded ||
        _routingCoverageGeoJsonReady ||
        _routingCoverageSyncRunning ||
        controller == null ||
        geoJson == null) {
      return;
    }
    _routingCoverageSyncRunning = true;
    try {
      await controller.addGeoJsonSource(_kRoutingCoverageSourceId, geoJson);
      await controller.addLineLayer(
        _kRoutingCoverageSourceId,
        _kRoutingCoverageLayerId,
        LineLayerProperties(
          lineColor: Theme.of(context).brightness == Brightness.dark
              ? '#ffb45c'
              : '#d96b00',
          lineWidth: const [
            Expressions.interpolate,
            ['linear'],
            [Expressions.zoom],
            3,
            1.5,
            9,
            3.0,
          ],
          lineOpacity: 0.9,
          lineDasharray: const [2.0, 1.5],
          lineCap: 'round',
          lineJoin: 'round',
        ),
        belowLayerId: kOpenFreeMapBasemapOverlayBelowLayerId,
        maxzoom: _kRoutingCoverageMaxZoom,
        enableInteraction: false,
      );
      if (!mounted || !identical(controller, _mapController)) return;
      _routingCoverageGeoJsonReady = true;
    } catch (error, stackTrace) {
      log.w(
        'Adding RadlNavi routing boundary failed',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      _routingCoverageSyncRunning = false;
    }
  }

  void _retryOverlaySync(MapScreenViewModel model) {
    if (!mounted || !_styleLoaded || _mapController == null) return;
    _overlaySyncRetryTimer?.cancel();
    final delay = Duration(
      milliseconds: min(2000, 100 * (1 << min(_overlaySyncRetryCount, 4))),
    );
    _overlaySyncRetryCount++;
    _overlaySyncRetryTimer = Timer(delay, () {
      if (mounted) _scheduleOverlaySync(model);
    });
  }

  /// Identifies the current radl / gesamtnetz overlay set (not route/destination).
  ///
  /// The model replaces the network only together with a new
  /// [MapScreenViewModel.networkRevision]. Overlay syncs run on every rebuild
  /// (about every 2 s while riding), so copying, sorting and hashing every
  /// polyline here would repeat the whole network's work without new data.
  int _networkFingerprint(MapScreenViewModel model) => Object.hash(
        model.loading,
        model.isRadlvorrangnetzVisible,
        model.isGesamtnetzVisible,
        model.networkRevision,
      );

  int _routeFingerprint(MapScreenViewModel model) {
    final r = model.route.route;
    final pts = r?.points;
    final connector = r?.destinationConnector;
    double? lat1, lng1, lat2, lng2;
    if (pts != null && pts.isNotEmpty) {
      lat1 = pts.first.latitude;
      lng1 = pts.first.longitude;
      lat2 = pts.last.latitude;
      lng2 = pts.last.longitude;
    }
    return Object.hash(
      model.route.state,
      r, // A variant can have the same endpoints but different interior modes.
      pts?.length,
      lat1,
      lng1,
      lat2,
      lng2,
      connector?.length,
      connector?.firstOrNull?.latitude,
      connector?.firstOrNull?.longitude,
      connector?.lastOrNull?.latitude,
      connector?.lastOrNull?.longitude,
      model.destination?.latLng.latitude,
      model.destination?.latLng.longitude,
      model.routeStart?.latLng.latitude,
      model.routeStart?.latLng.longitude,
      Object.hashAll(
        model.waypoints.expand(
          (place) => [
            place.latLng.latitude,
            place.latLng.longitude,
          ],
        ),
      ),
    );
  }

  Future<void> _syncOverlays(MapScreenViewModel model) async {
    final controller = _mapController;
    if (!_styleLoaded || controller == null) return;
    // Optional local POIs must never hold up route or network rendering.
    unawaited(_syncExamplePlaces());
    unawaited(_syncSecretTips());

    if (_overlaySyncRunning) {
      _overlaySyncQueued = true;
      return;
    }

    final routeFp = _routeFingerprint(model);
    final netFp = _networkFingerprint(model);
    final routeChanged = _lastRouteFingerprint != routeFp;
    final networkChanged = _lastSyncedNetworkFingerprint != netFp;
    if (!routeChanged && !networkChanged) {
      return;
    }

    _overlaySyncRunning = true;
    try {
      // Route is added first, then Radl-Netz (same anchor below basemap labels) so
      // ratings paint above the route. Destination uses [MapLibreMapController.addCircle]
      // and stays above these GeoJSON line layers.
      await _ensureRouteGeoJsonLayer(controller);
      if (networkChanged) {
        await _syncNetworkLayers(model, controller);
        if (!mounted || !identical(controller, _mapController)) return;
        _lastSyncedNetworkFingerprint = netFp;
      }
      if (routeChanged) {
        await _syncRouteAndDestinationLayers(model, controller);
        if (!mounted || !identical(controller, _mapController)) return;
        _lastRouteFingerprint = routeFp;
      }
      _overlaySyncRetryCount = 0;
    } catch (error, stackTrace) {
      // Native style setup can briefly reject source/layer operations directly
      // after onStyleLoaded (especially on slower Android devices). Keep the
      // model data and retry instead of requiring an app restart.
      log.w(
        'Map overlay sync failed; retrying',
        error: error,
        stackTrace: stackTrace,
      );
      _retryOverlaySync(model);
    } finally {
      _overlaySyncRunning = false;
      if (_overlaySyncQueued) {
        _overlaySyncQueued = false;
        _scheduleOverlaySync(model);
      }
    }
  }

  Future<void> _syncRouteAndDestinationLayers(
      MapScreenViewModel model, MapLibreMapController controller) async {
    for (final symbol in _routePlanSymbols) {
      await controller.removeSymbol(symbol);
    }
    _routePlanSymbols.clear();

    if (model.route.state == MapRouteState.SHOWN && model.route.route != null) {
      final route = model.route.route!;
      await controller.setGeoJsonSource(
        _kRouteSourceId,
        buildRouteDisplayGeoJson(route, dashed: false),
      );
      await controller.setGeoJsonSource(
        _kRouteOverlapSourceId,
        buildRouteOverlapGeoJson(route.points),
      );
      await controller.setGeoJsonSource(
        _kRouteConnectorSourceId,
        buildRouteDisplayGeoJson(route, dashed: true),
      );
    } else {
      await controller.setGeoJsonSource(_kRouteSourceId, {
        'type': 'FeatureCollection',
        'features': <dynamic>[],
      });
      await controller.setGeoJsonSource(_kRouteConnectorSourceId, {
        'type': 'FeatureCollection',
        'features': <dynamic>[],
      });
      await controller.setGeoJsonSource(
        _kRouteOverlapSourceId,
        buildRouteOverlapGeoJson(const []),
      );
    }

    if (model.destination != null) {
      const imageName = 'route-destination-flag-v3';
      if (!_routePointImages.contains(imageName)) {
        await controller.addImage(
          imageName,
          await _createRouteDestinationFlagImage(),
        );
        _routePointImages.add(imageName);
      }
      _routePlanSymbols.add(
        await controller.addSymbol(
          SymbolOptions(
            geometry: LatLng(
              model.destination!.latLng.latitude,
              model.destination!.latLng.longitude,
            ),
            iconImage: imageName,
            iconSize: 1.45,
            iconAnchor: 'bottom',
          ),
        ),
      );
    }

    final route = model.route.route;
    if (model.destination == null ||
        model.route.state == MapRouteState.NO_ROUTE) {
      _displayedRouteStartPoint = null;
    } else if (model.route.state == MapRouteState.SHOWN &&
        route != null &&
        route.points.isNotEmpty) {
      _displayedRouteStartPoint = route.points.first;
    }
    final startPoint = model.routeStart?.latLng ?? _displayedRouteStartPoint;
    if (startPoint != null) {
      const imageName = 'route-start-v2';
      if (!_routePointImages.contains(imageName)) {
        await controller.addImage(imageName, await _createRouteStartImage());
        _routePointImages.add(imageName);
      }
      _routePlanSymbols.add(
        await controller.addSymbol(
          SymbolOptions(
            geometry: LatLng(
              startPoint.latitude,
              startPoint.longitude,
            ),
            iconImage: imageName,
            iconSize: 1.45,
            iconAnchor: 'center',
          ),
        ),
      );
    }

    for (var index = 0; index < model.waypoints.length; index++) {
      final waypoint = model.waypoints[index];
      final geometry = LatLng(
        waypoint.latLng.latitude,
        waypoint.latLng.longitude,
      );
      final number = index + 1;
      final imageName = 'route-waypoint-$number';
      if (!_routeWaypointImages.contains(number)) {
        await controller.addImage(
          imageName,
          await _createRouteWaypointImage(number),
        );
        _routeWaypointImages.add(number);
      }
      _routePlanSymbols.add(
        await controller.addSymbol(
          SymbolOptions(
            geometry: geometry,
            iconImage: imageName,
            iconSize: 1.4,
            iconAnchor: 'center',
          ),
        ),
      );
    }

    if (mounted && kStoreScreenshots) {
      final pts = model.route.route?.points;
      final hasRoute = model.route.state == MapRouteState.SHOWN &&
          pts != null &&
          pts.isNotEmpty;
      setState(() {
        _storeScreenshotRouteVisualReady = hasRoute;
      });
    }
  }

  Future<Uint8List> _createRouteWaypointImage(int number) async {
    const size = 48.0;
    const center = ui.Offset(size / 2, size / 2);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawCircle(
      center,
      22,
      ui.Paint()..color = Colors.white,
    );
    canvas.drawCircle(
      center,
      19,
      ui.Paint()..color = AppColors.munichWaysOrange,
    );
    final textPainter = TextPainter(
      text: TextSpan(
        text: '$number',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 25,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    textPainter.paint(
      canvas,
      center - Offset(textPainter.width / 2, textPainter.height / 2),
    );
    final image =
        await recorder.endRecording().toImage(size.toInt(), size.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  Future<Uint8List> _createDrinkingWaterImage() async {
    const size = 72.0;
    const center = ui.Offset(size / 2, size / 2);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawCircle(center, 34, ui.Paint()..color = Colors.white);
    canvas.drawCircle(
      center,
      30,
      ui.Paint()..color = AppColors.mapRouteColor,
    );
    final drop = ui.Path()
      ..moveTo(36, 12)
      ..cubicTo(32, 21, 22, 32, 22, 42)
      ..cubicTo(22, 51, 28, 58, 36, 58)
      ..cubicTo(44, 58, 50, 51, 50, 42)
      ..cubicTo(50, 32, 40, 21, 36, 12)
      ..close();
    canvas.drawPath(drop, ui.Paint()..color = Colors.white);
    final image =
        await recorder.endRecording().toImage(size.toInt(), size.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  Future<Uint8List> _createPoiIconImage(IconData icon,
      {Color backgroundColor = AppColors.mapRouteColor}) async {
    const size = 72.0;
    const center = ui.Offset(size / 2, size / 2);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawCircle(center, 34, ui.Paint()..color = Colors.white);
    canvas.drawCircle(center, 30, ui.Paint()..color = backgroundColor);
    final painter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          color: Colors.white,
          fontSize: 39,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      center - Offset(painter.width / 2, painter.height / 2),
    );
    final image =
        await recorder.endRecording().toImage(size.toInt(), size.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  Future<Uint8List> _createRouteDestinationFlagImage() async {
    const width = 80.0;
    const height = 92.0;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final whiteOutline = ui.Paint()
      ..color = Colors.white
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeCap = ui.StrokeCap.round
      ..strokeJoin = ui.StrokeJoin.round;
    final redStroke = ui.Paint()
      ..color = AppColors.mapRed
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..strokeCap = ui.StrokeCap.round;
    const poleTop = ui.Offset(16, 8);
    const poleBottom = ui.Offset(16, 86);
    canvas.drawLine(poleTop, poleBottom, whiteOutline);
    canvas.drawLine(poleTop, poleBottom, redStroke);

    final flag = ui.Path()
      ..moveTo(16, 11)
      ..lineTo(70, 16)
      ..lineTo(56, 34)
      ..lineTo(70, 52)
      ..lineTo(16, 46)
      ..close();
    canvas.drawPath(flag, whiteOutline);
    canvas.save();
    canvas.clipPath(flag);
    const cell = 14.0;
    for (var row = 0; row < 4; row++) {
      for (var column = 0; column < 5; column++) {
        canvas.drawRect(
          ui.Rect.fromLTWH(
            14 + column * cell,
            8 + row * cell,
            cell,
            cell,
          ),
          ui.Paint()
            ..color = (row + column).isEven ? Colors.white : AppColors.mapRed,
        );
      }
    }
    canvas.restore();
    canvas.drawPath(flag, redStroke);

    final image = await recorder.endRecording().toImage(
          width.toInt(),
          height.toInt(),
        );
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  Future<Uint8List> _createRouteStartImage() async {
    const size = 64.0;
    const center = ui.Offset(size / 2, size / 2);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawCircle(center, 31, ui.Paint()..color = Colors.white);
    canvas.drawCircle(
      center,
      27,
      ui.Paint()..color = AppColors.munichWaysBlue,
    );
    final textPainter = TextPainter(
      text: const TextSpan(
        text: 'S',
        style: TextStyle(
          color: Colors.white,
          fontSize: 34,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    textPainter.paint(
      canvas,
      center - Offset(textPainter.width / 2, textPainter.height / 2),
    );
    final image =
        await recorder.endRecording().toImage(size.toInt(), size.toInt());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  Future<Uint8List> _createRouteOverlapArrowPairImage() async {
    const width = 96.0;
    const height = 38.0;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        const Rect.fromLTWH(2, 2, width - 4, height - 4),
        const Radius.circular(10),
      ),
      ui.Paint()..color = const Color(0xE6222630),
    );
    final white = ui.Paint()
      ..color = Colors.white
      ..style = ui.PaintingStyle.fill;

    final forward = ui.Path()
      ..moveTo(9, 15)
      ..lineTo(31, 15)
      ..lineTo(31, 9)
      ..lineTo(43, 19)
      ..lineTo(31, 29)
      ..lineTo(31, 23)
      ..lineTo(9, 23)
      ..close();
    final backward = ui.Path()
      ..moveTo(87, 15)
      ..lineTo(65, 15)
      ..lineTo(65, 9)
      ..lineTo(53, 19)
      ..lineTo(65, 29)
      ..lineTo(65, 23)
      ..lineTo(87, 23)
      ..close();
    for (final path in [forward, backward]) {
      canvas.drawPath(path, white);
    }

    final image = await recorder.endRecording().toImage(
          width.toInt(),
          height.toInt(),
        );
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  Future<void> _removeRouteGeoJsonLayers(
      MapLibreMapController controller) async {
    if (!_routeGeoJsonReady) return;
    try {
      await controller.removeLayer(_kRouteLayerId);
      await controller.removeLayer(_kRouteConnectorLayerId);
      await controller.removeSource(_kRouteSourceId);
      await controller.removeSource(_kRouteConnectorSourceId);
      await controller.removeSource(_kRouteOverlapSourceId);
    } catch (_) {
      // Style may have already dropped layers.
    }
  }

  Future<void> _ensureRouteGeoJsonLayer(
      MapLibreMapController controller) async {
    if (_routeGeoJsonReady) return;
    final routeColor = Theme.of(context).brightness == Brightness.dark
        ? AppColors.mapRouteColorDark
        : AppColors.mapRouteColor;
    final routeLineWidth =
        MapOverlayLineStyle.routeLineWidthForPlatform(defaultTargetPlatform);
    await controller.addGeoJsonSource(_kRouteSourceId, {
      'type': 'FeatureCollection',
      'features': <dynamic>[],
    });
    await controller.addGeoJsonSource(_kRouteConnectorSourceId, {
      'type': 'FeatureCollection',
      'features': <dynamic>[],
    });
    await controller.addGeoJsonSource(_kRouteOverlapSourceId, {
      'type': 'FeatureCollection',
      'features': <dynamic>[],
    });
    await controller.addLineLayer(
      _kRouteSourceId,
      _kRouteLayerId,
      LineLayerProperties(
        lineColor: _hexColor(routeColor),
        lineWidth: routeLineWidth,
        lineCap: 'round',
        lineJoin: 'round',
      ),
      belowLayerId: kOpenFreeMapBasemapOverlayBelowLayerId,
      enableInteraction: false,
    );
    await controller.addLineLayer(
      _kRouteConnectorSourceId,
      _kRouteConnectorLayerId,
      LineLayerProperties(
        lineColor: _hexColor(routeColor),
        lineWidth: const [
          Expressions.interpolate,
          ['linear'],
          [Expressions.zoom],
          10,
          4.0,
          17,
          5.0,
          20,
          6.0,
        ],
        // Short walking sections need visible gaps even at neighbourhood zoom.
        // Round caps and the full route width hid the gaps in short passages.
        lineCap: 'butt',
        lineJoin: 'round',
        lineDasharray: const [1.2, 1.5],
      ),
      belowLayerId: kOpenFreeMapBasemapOverlayBelowLayerId,
      enableInteraction: false,
    );
    _routeGeoJsonReady = true;
  }

  Future<void> _removeNetworkGeoJsonLayers(
      MapLibreMapController controller) async {
    if (!_networkGeoJsonReady) return;
    try {
      await controller.removeLayer(_kNetworkLayerHitRadlId);
      await controller.removeLayer(_kNetworkLayerHitGesamtId);
      await controller.removeLayer(_kRouteOverlapLayerId);
      await controller.removeLayer(_kNetworkLayerDashedRadlId);
      await controller.removeLayer(_kNetworkLayerVisibleRadlId);
      await controller.removeLayer(_kNetworkLayerCasingRadlId);
      await controller.removeLayer(_kNetworkLayerDashedGesamtId);
      await controller.removeLayer(_kNetworkLayerVisibleGesamtId);
      await controller.removeLayer(_kNetworkLayerCasingGesamtId);
      await controller.removeSource(_kNetworkSourceId);
    } catch (_) {
      // Style may have already dropped layers.
    }
  }

  Future<void> _ensureNetworkGeoJsonLayers(
      MapLibreMapController controller) async {
    if (_networkGeoJsonReady) return;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final networkWidth = dark
        ? MapOverlayLineStyle.darkNetworkLineWidthByZoom
        : MapOverlayLineStyle.radlLineWidthByZoom;
    final networkCasingWidth = dark
        ? MapOverlayLineStyle.darkNetworkCasingLineWidthByZoom
        : MapOverlayLineStyle.networkCasingLineWidthByZoom;
    final networkCasingColor = dark ? '#17232b' : '#ffffff';
    // Route must exist before Radl-Netz layers: all use the same basemap label
    // anchor so insertion order is route → gesamt → radl → hit (ratings on top).
    await _ensureRouteGeoJsonLayer(controller);
    await controller.addGeoJsonSource(_kNetworkSourceId, {
      'type': 'FeatureCollection',
      'features': <dynamic>[],
    });
    await controller.addLineLayer(
      _kNetworkSourceId,
      _kNetworkLayerCasingGesamtId,
      LineLayerProperties(
        lineColor: networkCasingColor,
        lineWidth: networkCasingWidth,
        lineOpacity: 0.9,
        lineCap: 'round',
        lineJoin: 'round',
      ),
      filter: [
        Expressions.equal,
        [Expressions.get, 'gesamtnetz'],
        true
      ],
      belowLayerId: kOpenFreeMapBasemapOverlayBelowLayerId,
      minzoom: _kGesamtnetzMinZoom,
      enableInteraction: false,
    );
    // Line style represents the Happy-Bike level, independent of network:
    // green/yellow are solid; red/black are dashed.
    await controller.addLineLayer(
      _kNetworkSourceId,
      _kNetworkLayerVisibleGesamtId,
      LineLayerProperties(
        lineColor: [Expressions.get, 'lineColor'],
        lineWidth: networkWidth,
        lineOpacity: MapOverlayLineStyle.gesamtNetzLineOpacityByZoom,
        lineCap: 'round',
        lineJoin: 'round',
      ),
      filter: [
        'all',
        [
          Expressions.equal,
          [Expressions.get, 'gesamtnetz'],
          true
        ],
        [
          Expressions.equal,
          [Expressions.get, 'lineDashed'],
          false
        ],
      ],
      belowLayerId: kOpenFreeMapBasemapOverlayBelowLayerId,
      minzoom: _kGesamtnetzMinZoom,
      enableInteraction: false,
    );
    await controller.addLineLayer(
      _kNetworkSourceId,
      _kNetworkLayerDashedGesamtId,
      LineLayerProperties(
        lineColor: [Expressions.get, 'lineColor'],
        lineWidth: networkWidth,
        lineOpacity: MapOverlayLineStyle.gesamtNetzLineOpacityByZoom,
        lineCap: 'round',
        lineJoin: 'round',
        lineDasharray: [1.25, 2],
      ),
      filter: [
        'all',
        [
          Expressions.equal,
          [Expressions.get, 'gesamtnetz'],
          true
        ],
        [
          Expressions.equal,
          [Expressions.get, 'lineDashed'],
          true
        ],
      ],
      belowLayerId: kOpenFreeMapBasemapOverlayBelowLayerId,
      minzoom: _kGesamtnetzMinZoom,
      enableInteraction: false,
    );
    await controller.addLineLayer(
      _kNetworkSourceId,
      _kNetworkLayerCasingRadlId,
      LineLayerProperties(
        lineColor: networkCasingColor,
        lineWidth: networkCasingWidth,
        lineOpacity: 0.9,
        lineCap: 'round',
        lineJoin: 'round',
      ),
      filter: [
        Expressions.equal,
        [Expressions.get, 'gesamtnetz'],
        false
      ],
      belowLayerId: kOpenFreeMapBasemapOverlayBelowLayerId,
      minzoom: _kRadlVorrangMinZoom,
      enableInteraction: false,
    );
    await controller.addLineLayer(
      _kNetworkSourceId,
      _kNetworkLayerDashedRadlId,
      LineLayerProperties(
        lineColor: [Expressions.get, 'lineColor'],
        lineWidth: networkWidth,
        lineOpacity: MapOverlayLineStyle.radlLineOpacityByZoom,
        lineCap: 'round',
        lineJoin: 'round',
        lineDasharray: [1.25, 2],
      ),
      filter: [
        'all',
        [
          Expressions.equal,
          [Expressions.get, 'gesamtnetz'],
          false
        ],
        [
          Expressions.equal,
          [Expressions.get, 'lineDashed'],
          true
        ],
      ],
      belowLayerId: kOpenFreeMapBasemapOverlayBelowLayerId,
      minzoom: _kRadlVorrangMinZoom,
      enableInteraction: false,
    );
    await controller.addLineLayer(
      _kNetworkSourceId,
      _kNetworkLayerVisibleRadlId,
      LineLayerProperties(
        lineColor: [Expressions.get, 'lineColor'],
        lineWidth: networkWidth,
        lineOpacity: MapOverlayLineStyle.radlLineOpacityByZoom,
        lineCap: 'round',
        lineJoin: 'round',
      ),
      filter: [
        'all',
        [
          Expressions.equal,
          [Expressions.get, 'gesamtnetz'],
          false
        ],
        [
          Expressions.equal,
          [Expressions.get, 'lineDashed'],
          false
        ],
      ],
      belowLayerId: kOpenFreeMapBasemapOverlayBelowLayerId,
      minzoom: _kRadlVorrangMinZoom,
      enableInteraction: false,
    );
    // lineOpacity must stay > 0: some MapLibre builds skip hit-testing for fully
    // transparent lines, so taps never reach feature#onTap.
    await controller.addLineLayer(
      _kNetworkSourceId,
      _kNetworkLayerHitGesamtId,
      const LineLayerProperties(
        lineColor: '#000000',
        lineWidth: MapOverlayLineStyle.networkHitLineWidthByZoom,
        lineOpacity: 0.01,
      ),
      filter: [
        Expressions.equal,
        [Expressions.get, 'gesamtnetz'],
        true
      ],
      belowLayerId: kOpenFreeMapBasemapOverlayBelowLayerId,
      minzoom: _kGesamtnetzMinZoom,
      enableInteraction: true,
    );
    await controller.addLineLayer(
      _kNetworkSourceId,
      _kNetworkLayerHitRadlId,
      const LineLayerProperties(
        lineColor: '#000000',
        lineWidth: MapOverlayLineStyle.networkHitLineWidthByZoom,
        lineOpacity: 0.01,
      ),
      filter: [
        Expressions.equal,
        [Expressions.get, 'gesamtnetz'],
        false
      ],
      belowLayerId: kOpenFreeMapBasemapOverlayBelowLayerId,
      minzoom: _kRadlVorrangMinZoom,
      enableInteraction: true,
    );
    if (!_routePointImages.contains(_kRouteOverlapImageId)) {
      await controller.addImage(
        _kRouteOverlapImageId,
        await _createRouteOverlapArrowPairImage(),
      );
      _routePointImages.add(_kRouteOverlapImageId);
    }
    await controller.addSymbolLayer(
      _kRouteOverlapSourceId,
      _kRouteOverlapLayerId,
      const SymbolLayerProperties(
        symbolPlacement: 'line',
        symbolSpacing: 180,
        iconImage: _kRouteOverlapImageId,
        iconSize: 1.0,
        iconAllowOverlap: true,
        iconIgnorePlacement: true,
        iconRotationAlignment: 'map',
        iconPitchAlignment: 'map',
      ),
      belowLayerId: kOpenFreeMapBasemapOverlayBelowLayerId,
      minzoom: 12,
      enableInteraction: false,
    );
    _networkGeoJsonReady = true;
  }

  Future<void> _syncNetworkLayers(
      MapScreenViewModel model, MapLibreMapController controller) async {
    final stopwatch = Stopwatch()..start();
    final visiblePolylines = model.polylines.toList();
    log.d(
      'network layer sync started: ${visiblePolylines.length} polylines, '
      'revision=${model.networkRevision}',
    );
    final result = buildNetworkGeoJson(
      visiblePolylines,
      (farbe) => _hexColor(AppColors.getPolylineColor(
        farbe,
        dark: Theme.of(context).brightness == Brightness.dark,
      )),
    );

    _streetDetailsByLineId
      ..clear()
      ..addAll(result.detailsByFeatureId);

    await _ensureNetworkGeoJsonLayers(controller);
    await controller.setGeoJsonSource(
        _kNetworkSourceId, result.featureCollection);
    stopwatch.stop();
    log.d(
      'network layer sync finished: ${result.detailsByFeatureId.length} '
      'features in ${stopwatch.elapsedMilliseconds} ms',
    );
    if (mounted && kStoreScreenshots) {
      setState(() {
        _storeScreenshotNetworkSynced = true;
      });
    }
  }

  void _startDrinkingWaterLoad({Stream<Map<String, dynamic>>? source}) {
    if (_drinkingWaterLoadStarted) return;
    _drinkingWaterLoadStarted = true;
    _drinkingWaterSubscription =
        (source ?? _poiGeoJsonRepository.drinkingWaterUpdates()).listen(
      (geoJson) {
        _drinkingWaterGeoJson = geoJson;
        if (!_firstDrinkingWaterData.isCompleted) {
          _firstDrinkingWaterData.complete(geoJson);
        }
        _scheduleDrinkingWaterSync();
      },
      onError: (Object error, StackTrace stackTrace) {
        log.w(
          'Drinking-water POI update failed',
          error: error,
          stackTrace: stackTrace,
        );
      },
      onDone: () {
        _drinkingWaterSubscription = null;
        if (_drinkingWaterGeoJson == null) {
          _drinkingWaterLoadStarted = false;
        }
      },
    );
  }

  Future<void> _reloadDrinkingWaterPois() async {
    await _drinkingWaterSubscription?.cancel();
    _drinkingWaterSubscription = null;
    _drinkingWaterLoadStarted = false;
    _firstDrinkingWaterData = Completer<Map<String, dynamic>>();
    // The cache is replaced only after a successful download.
    if (mounted) {
      _startDrinkingWaterLoad(
        source: _poiGeoJsonRepository.reload(
          PoiGeoJsonRepository.drinkingWaterUrl,
          'drinking-water',
        ),
      );
    }
  }

  void _startPublicToiletsLoad({Stream<Map<String, dynamic>>? source}) {
    if (_publicToiletsLoadStarted) return;
    _publicToiletsLoadStarted = true;
    _publicToiletsSubscription =
        (source ?? _poiGeoJsonRepository.publicToiletsUpdates()).listen(
      (geoJson) {
        _publicToiletsGeoJson = geoJson;
        if (!_firstPublicToiletsData.isCompleted) {
          _firstPublicToiletsData.complete(geoJson);
        }
        _schedulePublicToiletsSync();
      },
      onError: (Object error, StackTrace stackTrace) => log.w(
        'Public-toilet POI update failed',
        error: error,
        stackTrace: stackTrace,
      ),
      onDone: () {
        _publicToiletsSubscription = null;
        if (_publicToiletsGeoJson == null) _publicToiletsLoadStarted = false;
      },
    );
  }

  void _startRepairStationsLoad({Stream<Map<String, dynamic>>? source}) {
    if (_repairStationsLoadStarted) return;
    _repairStationsLoadStarted = true;
    _repairStationsSubscription =
        (source ?? _poiGeoJsonRepository.bicycleRepairStationsUpdates()).listen(
      (geoJson) {
        _repairStationsGeoJson = geoJson;
        if (!_firstRepairStationsData.isCompleted) {
          _firstRepairStationsData.complete(geoJson);
        }
        _scheduleRepairStationsSync();
      },
      onError: (Object error, StackTrace stackTrace) => log.w(
        'Bicycle-repair-station POI update failed',
        error: error,
        stackTrace: stackTrace,
      ),
      onDone: () {
        _repairStationsSubscription = null;
        if (_repairStationsGeoJson == null) _repairStationsLoadStarted = false;
      },
    );
  }

  Future<void> _reloadPublicToilets() async {
    await _publicToiletsSubscription?.cancel();
    _publicToiletsSubscription = null;
    _publicToiletsLoadStarted = false;
    _firstPublicToiletsData = Completer<Map<String, dynamic>>();
    if (mounted) {
      _startPublicToiletsLoad(
        source: _poiGeoJsonRepository.reload(
          PoiGeoJsonRepository.publicToiletsUrl,
          'public-toilet',
        ),
      );
    }
  }

  Future<void> _reloadRepairStations() async {
    await _repairStationsSubscription?.cancel();
    _repairStationsSubscription = null;
    _repairStationsLoadStarted = false;
    _firstRepairStationsData = Completer<Map<String, dynamic>>();
    if (mounted) {
      _startRepairStationsLoad(
        source: _poiGeoJsonRepository.reload(
          PoiGeoJsonRepository.bicycleRepairStationsUrl,
          'bicycle-repair-station',
        ),
      );
    }
  }

  Future<void> _navigateToNearbyPoi(
    MapScreenViewModel model,
    NearbyPoiType type,
  ) async {
    _appReviewPrompt.cancel();
    switch (type) {
      case NearbyPoiType.drinkingWater:
        _startDrinkingWaterLoad();
        break;
      case NearbyPoiType.publicToilet:
        _startPublicToiletsLoad();
        break;
      case NearbyPoiType.bicycleRepairStation:
        _startRepairStationsLoad();
        break;
    }
    Map<String, dynamic> geoJson;
    try {
      geoJson = switch (type) {
        NearbyPoiType.drinkingWater => _drinkingWaterGeoJson ??
            await _firstDrinkingWaterData.future
                .timeout(const Duration(seconds: 12)),
        NearbyPoiType.publicToilet => _publicToiletsGeoJson ??
            await _firstPublicToiletsData.future
                .timeout(const Duration(seconds: 12)),
        NearbyPoiType.bicycleRepairStation => _repairStationsGeoJson ??
            await _firstRepairStationsData.future
                .timeout(const Duration(seconds: 12)),
      };
    } catch (error, stackTrace) {
      log.w(
        'Waiting for nearby POIs failed',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      scaffoldMessengerKey.currentState?.showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.isEnglish
                ? 'Nearby places could not be loaded.'
                : 'Orte in der Nähe konnten nicht geladen werden.',
          ),
        ),
      );
      return;
    }

    final position = _latestPosition ?? await model.resolveRouteStartPosition();
    if (!mounted) return;
    if (position == null) {
      scaffoldMessengerKey.currentState?.showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.isEnglish
                ? 'Your location could not be determined.'
                : 'Dein Standort konnte nicht ermittelt werden.',
          ),
        ),
      );
      return;
    }
    _latestPosition = position;
    final origin = latlong2.LatLng(position.latitude, position.longitude);
    final destination = switch (type) {
      NearbyPoiType.drinkingWater => nearestPoiPlace(
          geoJson,
          origin,
          fallbackName: context.l10n.isEnglish
              ? 'Drinking water fountain'
              : 'Trinkwasserbrunnen',
        ),
      NearbyPoiType.publicToilet => nearestPoiPlace(
          geoJson,
          origin,
          fallbackName:
              context.l10n.isEnglish ? 'Public toilet' : 'Öffentliche Toilette',
        ),
      NearbyPoiType.bicycleRepairStation => nearestPoiPlace(
          geoJson,
          origin,
          fallbackName: context.l10n.isEnglish
              ? 'Bicycle repair station'
              : 'Fahrrad-Servicestation',
        ),
    };
    if (destination == null) {
      scaffoldMessengerKey.currentState?.showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.isEnglish
                ? 'No matching place was found.'
                : 'Es wurde kein passender Ort gefunden.',
          ),
        ),
      );
      return;
    }
    final routeReady = await model.setDestinationAndCalculateRoute(destination);
    if (!mounted || !routeReady) return;
    await _startNavigation(model);
  }

  void _scheduleDrinkingWaterSync() {
    if (!_styleLoaded || _drinkingWaterGeoJson == null) return;
    if (_drinkingWaterSyncRunning) {
      _drinkingWaterSyncQueued = true;
      return;
    }
    _drinkingWaterSyncRunning = true;
    unawaited(_runDrinkingWaterSync());
  }

  Future<void> _runDrinkingWaterSync() async {
    try {
      do {
        _drinkingWaterSyncQueued = false;
        final controller = _mapController;
        final geoJson = _drinkingWaterGeoJson;
        if (!mounted || controller == null || geoJson == null) return;
        try {
          await _serializePoiStyleOperation(() async {
            if (!mounted ||
                !_styleLoaded ||
                !identical(controller, _mapController)) {
              return;
            }
            if (!_drinkingWaterGeoJsonReady) {
              await controller.addGeoJsonSource(
                _kDrinkingWaterSourceId,
                geoJson,
              );
              await controller.addImage(
                _kDrinkingWaterImageId,
                await _createDrinkingWaterImage(),
              );
              await controller.addSymbolLayer(
                _kDrinkingWaterSourceId,
                _kDrinkingWaterLayerId,
                const SymbolLayerProperties(
                  iconImage: _kDrinkingWaterImageId,
                  iconSize: .9,
                  iconAllowOverlap: true,
                  iconIgnorePlacement: false,
                ),
                belowLayerId: kOpenFreeMapBasemapOverlayBelowLayerId,
                minzoom: 14,
                enableInteraction: false,
              );
              _drinkingWaterGeoJsonReady = true;
            } else {
              await controller.setGeoJsonSource(
                _kDrinkingWaterSourceId,
                geoJson,
              );
            }
          });
        } catch (error, stackTrace) {
          // Style changes can race an optional background update. The latest
          // data remains in memory and is applied by the next style callback.
          _drinkingWaterGeoJsonReady = false;
          log.w(
            'Displaying drinking-water POIs failed',
            error: error,
            stackTrace: stackTrace,
          );
        }
      } while (_drinkingWaterSyncQueued);
    } finally {
      _drinkingWaterSyncRunning = false;
      if (_drinkingWaterSyncQueued) _scheduleDrinkingWaterSync();
    }
  }

  void _schedulePublicToiletsSync() {
    if (!_styleLoaded || _publicToiletsGeoJson == null) return;
    if (_publicToiletsSyncRunning) {
      _publicToiletsSyncQueued = true;
      return;
    }
    _publicToiletsSyncRunning = true;
    unawaited(_runPublicToiletsSync());
  }

  Future<void> _runPublicToiletsSync() async {
    try {
      do {
        _publicToiletsSyncQueued = false;
        final controller = _mapController;
        final geoJson = _publicToiletsGeoJson;
        if (!mounted || controller == null || geoJson == null) return;
        try {
          await _serializePoiStyleOperation(() async {
            if (!mounted ||
                !_styleLoaded ||
                !identical(controller, _mapController)) {
              return;
            }
            if (!_publicToiletsGeoJsonReady) {
              await controller.addGeoJsonSource(
                  _kPublicToiletsSourceId, geoJson);
              await controller.addImage(
                _kPublicToiletsImageId,
                await _createPoiIconImage(Icons.wc),
              );
              await controller.addSymbolLayer(
                _kPublicToiletsSourceId,
                _kPublicToiletsLayerId,
                const SymbolLayerProperties(
                  iconImage: _kPublicToiletsImageId,
                  iconSize: .9,
                  iconAllowOverlap: true,
                  iconIgnorePlacement: true,
                ),
                minzoom: 16,
                enableInteraction: false,
              );
              _publicToiletsGeoJsonReady = true;
            } else {
              await controller.setGeoJsonSource(
                  _kPublicToiletsSourceId, geoJson);
            }
          });
        } catch (error, stackTrace) {
          _publicToiletsGeoJsonReady = false;
          log.w('Displaying public-toilet POIs failed',
              error: error, stackTrace: stackTrace);
        }
      } while (_publicToiletsSyncQueued);
    } finally {
      _publicToiletsSyncRunning = false;
      if (_publicToiletsSyncQueued) _schedulePublicToiletsSync();
    }
  }

  void _scheduleRepairStationsSync() {
    if (!_styleLoaded || _repairStationsGeoJson == null) return;
    if (_repairStationsSyncRunning) {
      _repairStationsSyncQueued = true;
      return;
    }
    _repairStationsSyncRunning = true;
    unawaited(_runRepairStationsSync());
  }

  Future<void> _runRepairStationsSync() async {
    try {
      do {
        _repairStationsSyncQueued = false;
        final controller = _mapController;
        final geoJson = _repairStationsGeoJson;
        if (!mounted || controller == null || geoJson == null) return;
        try {
          await _serializePoiStyleOperation(() async {
            if (!mounted ||
                !_styleLoaded ||
                !identical(controller, _mapController)) {
              return;
            }
            if (!_repairStationsGeoJsonReady) {
              await controller.addGeoJsonSource(
                  _kRepairStationsSourceId, geoJson);
              await controller.addImage(
                _kRepairStationsImageId,
                await _createPoiIconImage(Icons.build),
              );
              await controller.addSymbolLayer(
                _kRepairStationsSourceId,
                _kRepairStationsLayerId,
                const SymbolLayerProperties(
                  iconImage: _kRepairStationsImageId,
                  iconSize: 1,
                  iconAllowOverlap: true,
                  iconIgnorePlacement: true,
                ),
                belowLayerId: kOpenFreeMapBasemapOverlayBelowLayerId,
                minzoom: 13,
                enableInteraction: false,
              );
              _repairStationsGeoJsonReady = true;
            } else {
              await controller.setGeoJsonSource(
                  _kRepairStationsSourceId, geoJson);
            }
          });
        } catch (error, stackTrace) {
          _repairStationsGeoJsonReady = false;
          log.w('Displaying bicycle-repair-station POIs failed',
              error: error, stackTrace: stackTrace);
        }
      } while (_repairStationsSyncQueued);
    } finally {
      _repairStationsSyncRunning = false;
      if (_repairStationsSyncQueued) _scheduleRepairStationsSync();
    }
  }

  Future<void> _syncExamplePlaces() async {
    final controller = _mapController;
    if (controller == null ||
        !_styleLoaded ||
        _examplePlacesGeoJsonReady ||
        _examplePlacesSyncRunning) return;
    _examplePlacesSyncRunning = true;
    bool isCurrent() =>
        mounted && _styleLoaded && identical(controller, _mapController);
    try {
      await _serializePoiStyleOperation(() async {
        if (!isCurrent() || _examplePlacesGeoJsonReady) return;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final style = ExamplePlacesMapStyle(dark: dark);
        // Check native state so a partially failed setup can recover on the
        // next overlay update instead of repeatedly adding a duplicate source.
        final sources = await controller.getSourceIds();
        if (!isCurrent()) return;
        if (!sources.contains(_kExamplePlacesSourceId)) {
          await controller.addGeoJsonSource(
            _kExamplePlacesSourceId,
            examplePlacesGeoJson(),
          );
        }
        if (!isCurrent()) return;
        final layers = await controller.getLayerIds();
        if (!isCurrent()) return;
        if (!layers.contains(_kExamplePlacesLayerId)) {
          final image = await _createPoiIconImage(Icons.star);
          if (!isCurrent()) return;
          await controller.addImage(
            _kExamplePlacesImageId,
            image,
          );
          if (!isCurrent()) return;
          await controller.addSymbolLayer(
            _kExamplePlacesSourceId,
            _kExamplePlacesLayerId,
            style.markers(_kExamplePlacesImageId),
            minzoom: 12,
            enableInteraction: false,
          );
        }
        if (!isCurrent()) return;
        if (!layers.contains(_kExamplePlacesLabelLayerId)) {
          await controller.addSymbolLayer(
            _kExamplePlacesSourceId,
            _kExamplePlacesLabelLayerId,
            style.labels,
            minzoom: 12,
            enableInteraction: false,
          );
        }
        if (mounted && identical(controller, _mapController)) {
          _examplePlacesGeoJsonReady = true;
        }
      });
    } catch (error, stackTrace) {
      log.w('Displaying example POIs failed',
          error: error, stackTrace: stackTrace);
    } finally {
      _examplePlacesSyncRunning = false;
      if (mounted && !identical(controller, _mapController)) {
        unawaited(_syncExamplePlaces());
      }
    }
  }

  Future<void> _syncSecretTips() async {
    final controller = _mapController;
    final data = mapViewModel.secretTipsGeoJson;
    final generation = _mapStyleGeneration;
    if (controller == null ||
        !_styleLoaded ||
        identical(_syncedSecretTips, data) && _secretTipsGeoJsonReady ||
        _secretTipsSyncRunning) return;
    _secretTipsSyncRunning = true;
    bool isCurrent() =>
        mounted &&
        _styleLoaded &&
        generation == _mapStyleGeneration &&
        identical(controller, _mapController);
    try {
      await _serializePoiStyleOperation(() async {
        if (!isCurrent()) return;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final style = ExamplePlacesMapStyle(dark: dark);
        // Check native state so a partially failed setup can recover on the
        // next overlay update instead of repeatedly adding a duplicate source.
        final sources = await controller.getSourceIds();
        if (!isCurrent()) return;
        if (!sources.contains(_kSecretTipsSourceId)) {
          await controller.addGeoJsonSource(
            _kSecretTipsSourceId,
            data,
          );
        }
        if (!isCurrent()) return;
        await controller.setGeoJsonSource(_kSecretTipsSourceId, data);
        if (!isCurrent()) return;
        final layers = await controller.getLayerIds();
        if (!isCurrent()) return;
        if (!layers.contains(_kSecretTipsLayerId)) {
          final image = await _createPoiIconImage(Icons.diamond,
              backgroundColor: AppColors.mapGreen);
          if (!isCurrent()) return;
          await controller.addImage(
            _kSecretTipsImageId,
            image,
          );
          if (!isCurrent()) return;
          await controller.addSymbolLayer(
            _kSecretTipsSourceId,
            _kSecretTipsLayerId,
            style.markers(_kSecretTipsImageId),
            minzoom: 12,
            enableInteraction: false,
          );
        }
        if (!isCurrent()) return;
        if (isCurrent()) {
          _secretTipsGeoJsonReady = true;
          _syncedSecretTips = data;
        }
      });
    } catch (error, stackTrace) {
      log.w('Displaying secret tips failed',
          error: error, stackTrace: stackTrace);
    } finally {
      _secretTipsSyncRunning = false;
      if (mounted &&
          (generation != _mapStyleGeneration ||
              !identical(controller, _mapController) ||
              !identical(data, mapViewModel.secretTipsGeoJson))) {
        unawaited(_syncSecretTips());
      }
    }
  }

  Future<void> _serializePoiStyleOperation(
    Future<void> Function() operation,
  ) async {
    final previous = _poiStyleOperationTail;
    final completed = Completer<void>();
    _poiStyleOperationTail = completed.future;
    try {
      await previous;
      await operation();
    } finally {
      completed.complete();
    }
  }
}
