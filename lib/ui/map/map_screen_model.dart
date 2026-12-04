import 'package:munich_ways/api/recent_searches_store.dart';
import 'package:munich_ways/model/secret_tip_geometry.dart';
import 'package:munich_ways/model/secret_tip.dart';
import 'package:munich_ways/api/saved_routes_store.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:munich_ways/api/brouter_api.dart';
import 'package:munich_ways/api/settings_store.dart';
import 'package:munich_ways/api/munichways/munichways_api.dart';
import 'package:munich_ways/api/radlnavi_api.dart';
import 'package:munich_ways/common/logger_setup.dart';
import 'package:munich_ways/model/place.dart';
import 'package:munich_ways/model/map_background.dart';
import 'package:munich_ways/model/polyline.dart';
import 'package:munich_ways/model/saved_route.dart';
import 'package:munich_ways/model/street_details.dart';
import 'package:munich_ways/routing/radlnavi_region.dart';
import 'package:munich_ways/routing/route_error_message.dart';
import 'package:munich_ways/routing/routing_preferences.dart';
import 'package:munich_ways/routing/routing_provider.dart';
import 'package:munich_ways/routing/routing_service.dart';
import 'package:munich_ways/routing/routing_warmup.dart';
import 'package:munich_ways/screenshots/store_screenshot_config.dart';
import 'package:munich_ways/ui/map/map_route_state.dart';
import 'package:munich_ways/ui/map/navigation_screen_awake.dart';

/// Which horizontal edge the map side control column is pinned to.
enum MapSidePanelEdge {
  left,
  right,
}

enum _NavigationState { idle, active, paused }

enum _MapPreference {
  background,
  perspective,
  button,
  radlvorrangnetz,
  gesamtnetz,
  zoom,
  side
}

class MapScreenViewModel extends ChangeNotifier {
  // Limit inactivity, not total download time; the API reports byte progress.
  static const _ratingsRequestTimeout = Duration(seconds: 90);
  Future<bool>? _ratingsRefresh;

  static const _refreshLocationSettings = LocationSettings(
    accuracy: LocationAccuracy.medium,
    timeLimit: Duration(seconds: 10),
  );

  static const _routeStartLocationSettings = LocationSettings(
    accuracy: LocationAccuracy.medium,
    timeLimit: Duration(seconds: 8),
  );

  bool loading = false;

  bool _firstLoad = true;
  bool _initialLoadStarted = false;
  bool get initialLoadComplete => !_firstLoad;
  bool initialRatingsLoadFailed = false;

  /// Set true after [primeLocationForStoreScreenshots] finishes (success or hard failure).
  bool storeScreenshotLocationPrimeComplete = false;

  /// Zoom +/- overlay buttons; default on.
  bool _showZoomButtons = true;
  MapBackground _mapBackground = MapBackground.cyclingRating;
  bool _showMapButton = true;
  final _editedMapPreferences = <_MapPreference>{};
  late final Future<void> _settingsLoaded;

  MapBackground get mapBackground => _mapBackground;
  bool get showMapButton => _showMapButton;
  bool get canChangeMapBackground =>
      (!navigationStarted || _navigationState == _NavigationState.paused) &&
      !navigationStartPending;

  void setMapBackground(MapBackground value) {
    if (!canChangeMapBackground || value == _mapBackground) return;
    _mapBackground = value;
    _editedMapPreferences.add(_MapPreference.background);
    notifyListeners();
    _persistSettings();
  }

  void setShowMapButton(bool value) {
    if (_showMapButton == value) return;
    _showMapButton = value;
    _editedMapPreferences.add(_MapPreference.button);
    notifyListeners();
    _persistSettings();
  }

  /// Side column for layers / location / compass (zoom if enabled).
  MapSidePanelEdge _sidePanelEdge = MapSidePanelEdge.right;

  bool get showZoomButtons => _showZoomButtons;

  MapSidePanelEdge get sidePanelEdge => _sidePanelEdge;

  void setShowZoomButtons(bool value) {
    if (_showZoomButtons == value) return;
    _showZoomButtons = value;
    _editedMapPreferences.add(_MapPreference.zoom);
    notifyListeners();
    _persistSettings();
  }

  void setSidePanelEdge(MapSidePanelEdge value) {
    if (_sidePanelEdge == value) return;
    _sidePanelEdge = value;
    _editedMapPreferences.add(_MapPreference.side);
    notifyListeners();
    _persistSettings();
  }

  void setVoiceGuidanceEnabled(bool value) {
    if (_voiceGuidanceEnabled == value) return;
    _voiceGuidanceEnabled = value;
    notifyListeners();
    _settingsStore.saveVoiceGuidanceEnabled(value).catchError(
      (Object e, StackTrace st) {
        log.e(
          'Failed to save voice guidance setting',
          error: e,
          stackTrace: st,
        );
      },
    );
  }

  void setAutomaticReroutingEnabled(bool value) {
    if (_automaticReroutingEnabled == value) return;
    _automaticReroutingEnabled = value;
    notifyListeners();
    _settingsStore.saveAutomaticReroutingEnabled(value).catchError(
          (Object e, StackTrace st) => log.e(
            'Failed to save automatic rerouting setting',
            error: e,
            stackTrace: st,
          ),
        );
  }

  void setRoutingMode(RoutingMode value) {
    if (_routingMode == value) return;
    _routingPreferencesEdited = true;
    _routingMode = value;
    _routeRecommendation = null;
    _clearTemporaryShortestRoute();
    notifyListeners();
    _warmUpChangedRouteType();
    _settingsStore.saveRoutingMode(value).catchError(
      (Object e, StackTrace st) {
        log.e('Failed to save routing mode', error: e, stackTrace: st);
      },
    );
    _settingsStore.saveRouteRecommendation(null);
    if (destination != null) {
      unawaited(_requestRoute());
    }
  }

  void setBRouterProfile(BRouterProfile value) {
    if (_bRouterProfile == value) return;
    _routingPreferencesEdited = true;
    _bRouterProfile = value;
    _routeRecommendation = null;
    _clearTemporaryShortestRoute();
    notifyListeners();
    _warmUpChangedRouteType();
    _settingsStore.saveBRouterProfile(value).catchError(
      (Object e, StackTrace st) {
        log.e('Failed to save BRouter profile', error: e, stackTrace: st);
      },
    );
    _settingsStore.saveRouteRecommendation(null);
    if (destination != null) {
      unawaited(_requestRoute());
    }
  }

  Future<void> _persistSettings() async {
    try {
      // Merge untouched preferences before saving an early user interaction.
      // Otherwise choosing a background could overwrite saved network flags.
      await _settingsLoaded;
      if (_disposed) return;
      await _settingsStore.saveMapSettings(
        showZoomButtons: _showZoomButtons,
        sidePanelEdgeName: _sidePanelEdge.name,
        mapBackground: _mapBackground,
        showMapButton: _showMapButton,
        radlvorrangnetzVisible: _isRadlvorrangnetzVisible,
        gesamtnetzVisible: _isGesamtnetzVisible,
      );
    } catch (e, st) {
      log.e('Failed to save settings', error: e, stackTrace: st);
    }
  }

  void _applyLoadedSettings(SettingsData data) {
    if (_disposed) return;
    final showZoomButtons = _editedMapPreferences.contains(_MapPreference.zoom)
        ? _showZoomButtons
        : data.showZoomButtons;
    final background =
        !_editedMapPreferences.contains(_MapPreference.background) &&
                canChangeMapBackground
            ? data.mapBackground
            : _mapBackground;
    final showMapButton = _editedMapPreferences.contains(_MapPreference.button)
        ? _showMapButton
        : data.showMapButton;
    final radlvorrangnetz =
        _editedMapPreferences.contains(_MapPreference.radlvorrangnetz)
            ? _isRadlvorrangnetzVisible
            : data.radlvorrangnetzVisible;
    final gesamtnetz = _editedMapPreferences.contains(_MapPreference.gesamtnetz)
        ? _isGesamtnetzVisible
        : data.gesamtnetzVisible;
    final edge = _editedMapPreferences.contains(_MapPreference.side)
        ? _sidePanelEdge
        : data.sidePanelEdgeName == 'left'
            ? MapSidePanelEdge.left
            : MapSidePanelEdge.right;
    final map3dEnabled =
        _editedMapPreferences.contains(_MapPreference.perspective)
            ? _map3dEnabled
            : data.map3dEnabled;
    final routingMode =
        _routingPreferencesEdited ? _routingMode : data.routingMode;
    final profile =
        _routingPreferencesEdited ? _bRouterProfile : data.bRouterProfile;
    final recommendation = _routingPreferencesEdited
        ? _routeRecommendation
        : data.routeRecommendation;
    if (map3dEnabled == _map3dEnabled &&
        showZoomButtons == _showZoomButtons &&
        background == _mapBackground &&
        showMapButton == _showMapButton &&
        radlvorrangnetz == _isRadlvorrangnetzVisible &&
        gesamtnetz == _isGesamtnetzVisible &&
        edge == _sidePanelEdge &&
        data.voiceGuidanceEnabled == _voiceGuidanceEnabled &&
        data.automaticReroutingEnabled == _automaticReroutingEnabled &&
        routingMode == _routingMode &&
        profile == _bRouterProfile &&
        recommendation == _routeRecommendation) {
      return;
    }
    _map3dEnabled = map3dEnabled;
    if (!map3dEnabled) _mapInspectionTilt = 0;
    _showZoomButtons = showZoomButtons;
    _mapBackground = background;
    _showMapButton = showMapButton;
    _isRadlvorrangnetzVisible = radlvorrangnetz;
    _isGesamtnetzVisible = gesamtnetz;
    _sidePanelEdge = edge;
    _voiceGuidanceEnabled = data.voiceGuidanceEnabled;
    _automaticReroutingEnabled = data.automaticReroutingEnabled;
    _routingMode = routingMode;
    _bRouterProfile = profile;
    _routeRecommendation = recommendation;
    notifyListeners();
  }

  double? bearing;

  MapRoute route = MapRoute(null, MapRouteState.NO_ROUTE);

  Set<MPolyline> get polylines {
    Set<MPolyline> tempPolylines = _polylinesGesamtnetz
        .where((polyline) =>
            (polyline.isGesamtnetz && _isGesamtnetzVisible) ||
            (polyline.isRadlVorrangNetz && _isRadlvorrangnetzVisible))
        .toSet();
    return tempPolylines;
  }

  Place? destination = null;
  Place? routeStart;
  final List<Place> waypoints = [];
  SavedRoute? selectedSavedRoute;
  bool _originalRoute = false;
  bool get isOriginalRoute => _originalRoute;
  int _routePlanRevision = 0;
  int _lastPassedWaypointIndex = -1;

  bool get hasCustomRoute => routeStart != null || waypoints.isNotEmpty;

  bool _isRadlvorrangnetzVisible = true;
  bool _isGesamtnetzVisible = true;

  bool get isRadlvorrangnetzVisible {
    return _isRadlvorrangnetzVisible;
  }

  bool get isGesamtnetzVisible {
    return _isGesamtnetzVisible;
  }

  LocationState locationState = LocationState.NOT_AVAILABLE;
  _NavigationState _navigationState = _NavigationState.idle;
  bool get navigationStarted => _navigationState != _NavigationState.idle;
  Future<bool>? _navigationStartRequest;
  bool get navigationStartPending => _navigationStartRequest != null;
  bool get navigationPaused =>
      navigationStarted &&
      (_navigationState == _NavigationState.paused ||
          locationState == LocationState.NOT_AVAILABLE);
  bool get navigationActive => navigationStarted && !navigationPaused;
  double navigationTilt = 50;
  bool _map3dEnabled = true;
  bool get map3dEnabled => _map3dEnabled;
  double _mapInspectionTilt = 0;
  double get mapInspectionTilt => _mapInspectionTilt;

  void setMap3dEnabled(bool value) {
    if (value == _map3dEnabled) return;
    _map3dEnabled = value;
    _mapInspectionTilt = value ? 50 : 0;
    navigationTilt = _mapInspectionTilt;
    _editedMapPreferences.add(_MapPreference.perspective);
    notifyListeners();
    unawaited(_persistMap3dEnabled());
  }

  Future<void> _persistMap3dEnabled() async {
    await _settingsLoaded;
    if (_disposed) return;
    try {
      await _settingsStore.saveMap3dEnabled(_map3dEnabled);
    } catch (e, st) {
      log.e('Failed to save 3D setting', error: e, stackTrace: st);
    }
  }

  void resetMapInspectionTilt() => _mapInspectionTilt = 0;

  void recordNavigationTilt(double tilt) {
    if (!_map3dEnabled || !tilt.isFinite) return;
    _mapInspectionTilt = tilt.clamp(0, 60);
    if (navigationActive) navigationTilt = _mapInspectionTilt;
  }

  void resetNavigationPerspective() => navigationTilt = 50;

  /// A deliberate pause is independent of inspecting or rotating the map.
  void pauseNavigation() {
    if (!navigationStarted || _navigationState == _NavigationState.paused)
      return;
    _navigationState = _NavigationState.paused;
    resetMapInspectionTilt();
    if (locationState != LocationState.NOT_AVAILABLE) {
      locationState = LocationState.DISPLAY;
    }
    notifyListeners();
  }

  /// Called only after fresh, confirmed movement and the map-gesture delay.
  /// Does not restart guidance, request a route or change the camera zoom.
  bool resumeNavigationCameraFollowing() {
    if (!navigationActive || locationState != LocationState.DISPLAY)
      return false;
    locationState = LocationState.FOLLOW_AND_ROTATE_MAP;
    notifyListeners();
    return true;
  }

  bool _voiceGuidanceEnabled = false;
  bool get voiceGuidanceEnabled => _voiceGuidanceEnabled;
  bool _automaticReroutingEnabled = true;
  bool get automaticReroutingEnabled =>
      _automaticReroutingEnabled && !_originalRoute;
  bool get voiceGuidanceAvailable =>
      route.route?.supportsVoiceGuidance ?? false;
  bool _routingPreferencesEdited = false;
  RoutingMode _routingMode = RoutingMode.automatic;
  RoutingMode get routingMode => _routingMode;
  BRouterProfile _bRouterProfile = BRouterProfile.trekking;
  BRouterProfile get bRouterProfile => _bRouterProfile;
  RouteRecommendation? _routeRecommendation = RouteRecommendation.standard;
  RouteRecommendation? get routeRecommendation => _routeRecommendation;

  Set<MPolyline> _polylinesGesamtnetz = {};
  Map<String, StreetDetails> _streetDetailsByFeatureId = {};
  late final RecentSearchesStore _detailDestinationsStore;
  Place? _detailDestinationToRemember;
  Map<String, SecretTip> _secretTips = {};
  SecretTip? secretTipForId(String? id) => _secretTips[id];
  Map<String, dynamic> _secretTipsGeoJson = {
    'type': 'FeatureCollection',
    'features': <dynamic>[],
  };
  Map<String, dynamic> get secretTipsGeoJson => _secretTipsGeoJson;
  int _networkRevision = 0;
  int get networkRevision => _networkRevision;
  bool get hasRatings => _polylinesGesamtnetz.isNotEmpty;

  StreetDetails? streetDetailsForFeatureId(dynamic rawId) {
    if (rawId == null) return null;
    return _streetDetailsByFeatureId[rawId.toString()];
  }

  Future<void> _loadStreetDetailsInBackground(
      {bool forceRefresh = false}) async {
    try {
      final details = await _munichwaysApi.getStreetDetails(
        forceRefresh: forceRefresh,
      );
      if (_disposed) return;
      _streetDetailsByFeatureId = details;
      _secretTips = groupSecretTips(details.values);
      _secretTipsGeoJson = {
        'type': 'FeatureCollection',
        'features': [
          for (final entry in _secretTips.entries)
            {
              'type': 'Feature',
              'geometry': {
                'type': 'Point',
                'coordinates': [
                  entry.value.location.longitude,
                  entry.value.location.latitude,
                ]
              },
              'properties': {
                'amenity': 'munichways_secret_tip',
                'munichways_id': entry.key,
                'name': entry.value.details.name,
              },
            },
        ],
      };
      notifyListeners();
      log.d('street details loaded in background: ${details.length}');
    } catch (e, st) {
      // Details are optional. Ratings, routing and navigation remain usable.
      log.e(
        'Street details background load failed',
        error: e,
        stackTrace: st,
      );
    }
  }

  MunichwaysApi _munichwaysApi = MunichwaysApi();
  late final RoutingService _routingService;
  late final RoutingWarmup _routingWarmup;
  bool _disposed = false;
  late final NavigationScreenAwake _screenAwake;
  late final SettingsStore _settingsStore;
  late final SavedRoutesStore _snapshotStore;

  late Stream<String> errorMsgs;
  late StreamController<String> _errorMsgsController;

  late Stream showLocationPermissionDialog;
  late StreamController _permissionStreamController;

  late Stream showEnableLocationServiceDialog;
  late StreamController _showEnableLocationServiceDialogController;

  late Stream<StreetDetails?> showStreetDetails;
  late StreamController<StreetDetails?> showStreetDetailsController;

  late Stream<LatLng> currentLocationBtnClickedStream;
  late StreamController<LatLng> currentLocationBtnClickedController;

  late Stream<Place> destinationStream;
  late StreamController<Place> _destinationStreamController;

  late Stream<MapRoute> routeStream;
  late StreamController<MapRoute> _routeStreamController;

  MapScreenViewModel({
    RoutingService? routingService,
    SettingsStore? store,
    SavedRoutesStore? snapshotStore,
    MunichwaysApi? munichwaysApi,
    Future<void> Function(bool)? setScreenAwake,
    RecentSearchesStore? detailDestinationsStore,
  }) {
    _screenAwake = NavigationScreenAwake(
      navigationActive: () => navigationActive,
      setEnabled: setScreenAwake,
    );
    addListener(_synchronizeScreenAwake);
    _routingService = routingService ??
        RoutingService(
          radlNavi: RadlNaviApi(),
          bRouter: BRouterApi(),
          radlNaviCoverage: RadlNaviRegion.shared,
        );
    _routingWarmup = RoutingWarmup(_routingService.warmUp);
    _detailDestinationsStore = detailDestinationsStore ?? recentSearchesRepo;
    _settingsStore = store ?? settingsStore;
    _snapshotStore = snapshotStore ?? savedRoutesStore;
    _munichwaysApi = munichwaysApi ?? MunichwaysApi();
    _errorMsgsController = StreamController();
    errorMsgs = _errorMsgsController.stream;
    _permissionStreamController = StreamController();
    showLocationPermissionDialog = _permissionStreamController.stream;
    _showEnableLocationServiceDialogController = StreamController();
    showEnableLocationServiceDialog =
        _showEnableLocationServiceDialogController.stream;
    showStreetDetailsController = StreamController<StreetDetails?>();
    showStreetDetails = showStreetDetailsController.stream;
    currentLocationBtnClickedController = StreamController();
    currentLocationBtnClickedStream =
        currentLocationBtnClickedController.stream;
    _destinationStreamController = StreamController();
    destinationStream = _destinationStreamController.stream;
    _routeStreamController = StreamController();
    routeStream = _routeStreamController.stream;

    _settingsLoaded = _settingsStore.load().then<void>((data) {
      _applyLoadedSettings(data);
    }).catchError((Object e, StackTrace st) {
      log.e('Failed to load settings', error: e, stackTrace: st);
    });
    // After the local settings, which decide the route type; nothing waits
    // for the answer.
    unawaited(_settingsLoaded.then((_) {
      if (!_disposed) _routingWarmup.start(routingWarmupVariant);
    }));
  }

  /// RadlNavi variant the next route will most likely use; null while every
  /// route goes to BRouter. Follows [RoutingService.route].
  @visibleForTesting
  String? get routingWarmupVariant {
    final variant = selectedRouteVariant;
    if (variant != RouteVariant.standard) return variant.name;
    if (_routingMode == RoutingMode.bRouterEverywhere) {
      return _bRouterProfile == BRouterProfile.shortest
          ? RouteVariant.direct.name
          : null;
    }
    return variant.name;
  }

  void _warmUpChangedRouteType() =>
      _routingWarmup.variantChanged(routingWarmupVariant);

  /// The app left the foreground (screen off or another app).
  void appBackgrounded() => _routingWarmup.background();

  /// The app is visible again.
  void appResumed() => _routingWarmup.resumed(routingWarmupVariant);

  void _displayErrorMsg(String msg) {
    _errorMsgsController.add(msg);
  }

  void _synchronizeScreenAwake() {
    unawaited(_screenAwake.synchronize());
  }

  void onMapReady() {
    if (kStoreScreenshots) {
      unawaited(primeLocationForStoreScreenshots());
    }
  }

  void startInitialLoad() {
    if (_initialLoadStarted) return;
    _initialLoadStarted = true;
    // Local ratings are available first; online enrichment stays independent
    // of map, location and routing and tolerates a slow but active download.
    unawaited(refreshRadlnetze());
  }

  /// Requests a fresh GPS fix so Android's cached last-known location is updated.
  /// Returns false without requesting a fix when system location is disabled.
  Future<bool> refreshCurrentLocationFix() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      locationState = LocationState.NOT_AVAILABLE;
      notifyListeners();
      return false;
    }
    try {
      await Geolocator.getCurrentPosition(
        locationSettings: _refreshLocationSettings,
      );
      return true;
    } catch (e, st) {
      log.d('refreshCurrentLocationFix failed', error: e, stackTrace: st);
      return false;
    }
  }

  /// Prefer a live fix for routing; fall back to last known if GPS is slow.
  Future<Position?> resolveRouteStartPosition() async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: _routeStartLocationSettings,
      );
    } catch (e, st) {
      log.d(
        'resolveRouteStartPosition: getCurrentPosition failed, trying last known',
        error: e,
        stackTrace: st,
      );
      return Geolocator.getLastKnownPosition();
    }
  }

  /// Obtains permission and a GPS fix without entering follow/compass tracking.
  /// Used for App Store screenshot automation so the map stays in a stable overview.
  Future<void> primeLocationForStoreScreenshots() async {
    if (!kStoreScreenshots) return;
    storeScreenshotLocationPrimeComplete = false;
    notifyListeners();

    final isLocationServiceEnabled =
        await Geolocator.isLocationServiceEnabled();
    if (!isLocationServiceEnabled) {
      locationState = LocationState.NOT_AVAILABLE;
      storeScreenshotLocationPrimeComplete = true;
      notifyListeners();
      return;
    }

    var permission = await Geolocator.checkPermission();
    switch (permission) {
      case LocationPermission.denied:
        permission = await Geolocator.requestPermission();
        if (permission != LocationPermission.whileInUse &&
            permission != LocationPermission.always) {
          locationState = LocationState.NOT_AVAILABLE;
          storeScreenshotLocationPrimeComplete = true;
          notifyListeners();
          return;
        }
        break;
      case LocationPermission.deniedForever:
        locationState = LocationState.NOT_AVAILABLE;
        storeScreenshotLocationPrimeComplete = true;
        notifyListeners();
        return;
      case LocationPermission.unableToDetermine:
        locationState = LocationState.NOT_AVAILABLE;
        storeScreenshotLocationPrimeComplete = true;
        notifyListeners();
        return;
      case LocationPermission.whileInUse:
      case LocationPermission.always:
        break;
    }

    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
        ),
      );
      locationState = LocationState.DISPLAY;
      notifyListeners();
      currentLocationBtnClickedController.add(
        LatLng(position.latitude, position.longitude),
      );
    } catch (e, st) {
      log.e('primeLocationForStoreScreenshots', error: e, stackTrace: st);
      locationState = LocationState.NOT_AVAILABLE;
      notifyListeners();
    } finally {
      storeScreenshotLocationPrimeComplete = true;
      notifyListeners();
    }
  }

  /// Toggle follow mode and notify the UI. MapLibre's native tracking mode
  /// centres the camera automatically once active, so no manual [animateCamera]
  /// call is made here. On Android, calling [animateCamera] with a new lat/lng
  /// target while tracking mode is active fires [onCameraTrackingDismissed],
  /// which would immediately cancel tracking.
  Future<void> _enterLocationFollowAndCenterCamera() async {
    if (locationState == LocationState.FOLLOW) {
      locationState = LocationState.FOLLOW_AND_ROTATE_MAP;
    } else {
      locationState = LocationState.FOLLOW;
    }
    notifyListeners();
  }

  Future<void> onPressLocationBtn({
    bool permissionCheck = true,
    bool followLocation = true,
  }) async {
    log.d("onPressLocationBtn");
    bool isLocationServiceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!isLocationServiceEnabled) {
      locationState = LocationState.NOT_AVAILABLE;
      notifyListeners();
      if (permissionCheck) {
        _showEnableLocationServiceDialogController.add("");
      } else {
        log.d("location service disabled; continue without location");
      }
      return;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    log.d(permission);
    if (!permissionCheck &&
        (permission == LocationPermission.denied ||
            permission == LocationPermission.deniedForever)) {
      log.d("ignore missing permission");
      return;
    }
    switch (permission) {
      case LocationPermission.denied:
        final afterRequest = await Geolocator.requestPermission();
        log.d(afterRequest);
        if (afterRequest == LocationPermission.denied) {
          locationState = LocationState.NOT_AVAILABLE;
          notifyListeners();
          _displayErrorMsg("Standort Berechtigung fehlt.");
        } else if (afterRequest == LocationPermission.deniedForever) {
          _permissionStreamController.add("");
        } else if (afterRequest == LocationPermission.whileInUse ||
            afterRequest == LocationPermission.always) {
          if (followLocation) {
            await _enterLocationFollowAndCenterCamera();
          } else {
            locationState = LocationState.DISPLAY;
            notifyListeners();
          }
        } else if (afterRequest == LocationPermission.unableToDetermine) {
          _permissionStreamController.add("");
        }
        break;
      case LocationPermission.deniedForever:
        _permissionStreamController.add("");
        break;
      case LocationPermission.whileInUse:
      case LocationPermission.always:
        if (followLocation) {
          await _enterLocationFollowAndCenterCamera();
        } else {
          locationState = LocationState.DISPLAY;
          notifyListeners();
        }
        break;
      case LocationPermission.unableToDetermine:
        _permissionStreamController.add("");
        break;
    }
  }

  /// Enters turn-by-turn navigation tracking in one action.
  ///
  /// The regular location button deliberately cycles through follow modes.
  /// Navigation start instead advances directly to follow-and-rotate, while
  /// reusing the same location-service and permission handling.
  Future<bool> startNavigation() {
    final pending = _navigationStartRequest;
    if (pending != null) return pending;
    final revision = _routePlanRevision;
    final detailDestination = _detailDestinationToRemember;
    _selectionRevision++;
    _pendingVariant = null;
    final completion = Completer<bool>();
    final request = completion.future.whenComplete(() {
      _navigationStartRequest = null;
      if (!_disposed) notifyListeners();
    });
    _navigationStartRequest = request;
    notifyListeners();
    unawaited(_startNavigation(revision).then<void>((started) {
      final place = detailDestination;
      if (started &&
          !_disposed &&
          place != null &&
          identical(place, _detailDestinationToRemember) &&
          identical(place, destination)) {
        _detailDestinationToRemember = null;
        unawaited(_detailDestinationsStore
            .add(place)
            .catchError((Object error, StackTrace stackTrace) {
          log.w('Saving detail destination failed',
              error: error, stackTrace: stackTrace);
        }));
      }
      completion.complete(started);
    },
        onError: (Object error, StackTrace stackTrace) =>
            completion.completeError(error, stackTrace)));
    return request;
  }

  Future<bool> _startNavigation(int revision) async {
    if (_disposed || revision != _routePlanRevision) return false;
    if (locationState != LocationState.FOLLOW &&
        locationState != LocationState.FOLLOW_AND_ROTATE_MAP) {
      await onPressLocationBtn();
    }
    if (_disposed || revision != _routePlanRevision) return false;
    if (locationState != LocationState.FOLLOW &&
        locationState != LocationState.FOLLOW_AND_ROTATE_MAP) return false;

    final plannedStart = routeStart;
    if (!navigationStarted && plannedStart != null) {
      Position? from;
      try {
        from = await resolveRouteStartPosition()
            .timeout(const Duration(seconds: 16));
      } catch (error, stackTrace) {
        log.w('Resolving navigation start failed',
            error: error, stackTrace: stackTrace);
      }
      if (_disposed || revision != _routePlanRevision) return false;
      if (from == null || !from.latitude.isFinite || !from.longitude.isFinite) {
        _displayErrorMsg(
            'Keine Route, da kein aktueller Standort als Start vorhanden');
        return false;
      }
      final distance = Geolocator.distanceBetween(
        from.latitude,
        from.longitude,
        plannedStart.latLng.latitude,
        plannedStart.latLng.longitude,
      );
      if (distance > 30) {
        final previousRoute = route;
        final previousStops = List<Place>.of(waypoints);
        final wasOriginalRoute = _originalRoute;
        routeStart = null;
        waypoints.insert(0, plannedStart);
        _originalRoute = false;
        final ready =
            await _requestRoute(startPosition: from, keepShownRoute: true);
        if (!ready) {
          // Restore only our own failed attempt, never a newer user plan.
          if (!_disposed && _routePlanRevision == revision + 1) {
            routeStart = plannedStart;
            waypoints
              ..clear()
              ..addAll(previousStops);
            _originalRoute = wasOriginalRoute;
            route = previousRoute;
            _routePlanRevision++;
            _invalidateVariants();
            notifyListeners();
          }
          return false;
        }
      }
      routeStart = null;
      _lastPassedWaypointIndex = -1;
    }
    if (_disposed) return false;
    if (locationState == LocationState.FOLLOW_AND_ROTATE_MAP) {
      // A late planning choice must never replace navigation after departure.
      _selectionRevision++;
      _pendingVariant = null;
      resetNavigationPerspective();
      _navigationState = _NavigationState.active;
      unawaited(_screenAwake.synchronize(force: true));
      notifyListeners();
      return true;
    }

    if (locationState == LocationState.FOLLOW) {
      locationState = LocationState.FOLLOW_AND_ROTATE_MAP;
      // A late planning choice must never replace navigation after departure.
      _selectionRevision++;
      _pendingVariant = null;
      resetNavigationPerspective();
      _navigationState = _NavigationState.active;
      unawaited(_screenAwake.synchronize(force: true));
      notifyListeners();
    }
    return locationState == LocationState.FOLLOW_AND_ROTATE_MAP;
  }

  void toggleGesamtnetzVisible() {
    _isGesamtnetzVisible = !_isGesamtnetzVisible;
    _editedMapPreferences.add(_MapPreference.gesamtnetz);
    notifyListeners();
    _persistSettings();
  }

  void toggleRadvorrangnetzVisible() {
    _isRadlvorrangnetzVisible = !_isRadlvorrangnetzVisible;
    _editedMapPreferences.add(_MapPreference.radlvorrangnetz);
    notifyListeners();
    _persistSettings();
  }

  /// North-up / compass control: stop follow/compass tracking like a map gesture.
  void onCompassNorthUpPressed() {
    resetMapInspectionTilt();
    if (locationState == LocationState.NOT_AVAILABLE) {
      return;
    }
    locationState = LocationState.DISPLAY;
    notifyListeners();
  }

  Future<bool> refreshRadlnetze({
    Duration minimumLoadingDuration = Duration.zero,
    Duration requestTimeout = _ratingsRequestTimeout,
    bool forceRefresh = false,
  }) {
    // The initial fallback clears the blocking spinner before enrichment ends.
    // Reload must join that enrichment, not race it or clear its cache.
    return _ratingsRefresh ??= Future<bool>(() => _refreshRadlnetze(
          minimumLoadingDuration: minimumLoadingDuration,
          requestTimeout: requestTimeout,
          forceRefresh: forceRefresh,
        )).whenComplete(() => _ratingsRefresh = null);
  }

  Future<bool> _refreshRadlnetze({
    required Duration minimumLoadingDuration,
    required Duration requestTimeout,
    required bool forceRefresh,
  }) async {
    if (_disposed) return false;
    final startedAt = DateTime.now();
    final isInitialLoad = _firstLoad;
    loading = true;
    notifyListeners();
    var receivedData = false;
    var refreshFailed = false;
    var detailsLoadStarted = false;

    try {
      await for (final polylines in _munichwaysApi.getRadlvorrangnetzUpdates(
          responseTimeout: requestTimeout, forceRefresh: forceRefresh)) {
        if (_disposed) return false;
        log.d('ratings received by map model: ${polylines.length} polylines');
        _polylinesGesamtnetz = polylines;
        _networkRevision++;
        receivedData = true;
        if (!detailsLoadStarted) {
          detailsLoadStarted = true;
          // Prioritize the bundled geometry, then load full Munich details in
          // parallel with the lightweight Upper Bavaria update.
          unawaited(_loadStreetDetailsInBackground(forceRefresh: forceRefresh));
        }
        if (_firstLoad) {
          _firstLoad = false;
        }
        if (minimumLoadingDuration == Duration.zero) {
          loading = false;
        }
        log.d(
          'ratings ready: sourceSize=${polylines.length}, '
          'loading=$loading, revision=$_networkRevision',
        );
        notifyListeners();
      }
      return receivedData;
    } catch (e) {
      refreshFailed = true;
      if (!_disposed && !receivedData && !hasRatings) {
        _displayErrorMsg(
          'Bewertungen konnten nicht geladen werden. '
          'Die Karte kann weiterhin verwendet werden.',
        );
      }
      log.w(
          'Ratings update failed (timeout=${requestTimeout.inSeconds}s, '
          'localRatings=$hasRatings)',
          error: e);
      return false;
    } finally {
      final remaining =
          minimumLoadingDuration - DateTime.now().difference(startedAt);
      if (remaining > Duration.zero) {
        await Future<void>.delayed(remaining);
      }
      if (_firstLoad) {
        _firstLoad = false;
      }
      if (isInitialLoad || forceRefresh) {
        initialRatingsLoadFailed = refreshFailed || !receivedData;
      }
      loading = false;
      log.d(
        'ratings refresh finished: receivedData=$receivedData, '
        'loading=$loading, revision=$_networkRevision',
      );
      if (!_disposed) notifyListeners();
    }
  }

  /// Revalidates online ratings while preserving the usable downloaded cache.
  /// Repeated reloads join the current request and cannot create competing loads.
  Future<bool> reloadRadnetz() => refreshRadlnetze(
        minimumLoadingDuration: const Duration(milliseconds: 1500),
        forceRefresh: true,
      );

  bool get shortestRouteEnabled =>
      _routingMode == RoutingMode.bRouterEverywhere &&
      _bRouterProfile == BRouterProfile.shortest;

  /// A route-scoped alternative to the persisted routing preference.
  ///
  /// It remains active for retries and rerouting, but is cleared when the
  /// current route is ended or replaced with a new destination.
  RouteVariant? _routeVariantOverride;
  RouteVariant get _preferredRouteVariant =>
      _routeRecommendation == RouteRecommendation.discovery
          ? RouteVariant.discovery
          : RouteVariant.standard;
  RouteVariant get selectedRouteVariant =>
      _routeVariantOverride ?? _preferredRouteVariant;
  bool get temporaryShortestRouteEnabled =>
      selectedRouteVariant == RouteVariant.direct;
  bool get canSelectTemporaryShortestRoute =>
      !shortestRouteEnabled && !_originalRoute;

  /// Cached alternatives share one plan revision and never replace each other
  /// merely because a background request or comfort analysis completes.
  final Map<RouteVariant, MapRoute> _variants = {};
  final Map<RouteVariant, Future<bool>> _variantRequests = {};
  List<LatLng>? _variantCoordinates;

  /// Travel direction for the start of [_variantCoordinates]; only set for
  /// an automatic recalculation from the navigation fix.
  RouteStartHeading? _variantStartHeading;
  int _selectionRevision = 0;
  RouteVariant? _pendingVariant;
  RouteVariant? get pendingRouteType => _pendingVariant;
  bool? get pendingRouteVariant =>
      _pendingVariant == null ? null : _pendingVariant == RouteVariant.direct;
  MapRoute? routeVariantFor(RouteVariant variant) => _variants[variant];
  MapRoute? routeVariant(bool direct) =>
      routeVariantFor(direct ? RouteVariant.direct : _preferredRouteVariant);
  bool get hasRouteComparison =>
      canSelectTemporaryShortestRoute && _variants.isNotEmpty;

  Future<bool> setTemporaryShortestRouteEnabled(bool enabled) =>
      selectRouteVariant(
          enabled ? RouteVariant.direct : _preferredRouteVariant);

  Future<bool> selectRouteVariant(RouteVariant variant) async {
    if (_originalRoute) return false;
    if (variant == RouteVariant.direct && shortestRouteEnabled) return false;
    if (navigationStarted) {
      return _switchRouteVariantDuringNavigation(variant);
    }
    final selection = ++_selectionRevision;
    _pendingVariant = null;
    if (selectedRouteVariant == variant) {
      notifyListeners();
      return false;
    }
    if (destination == null || _variantCoordinates == null) {
      _routeVariantOverride = variant;
      notifyListeners();
      if (destination == null) {
        // The route follows once the destination is chosen.
        _warmUpChangedRouteType();
        return false;
      }
      return _requestRoute();
    }
    final revision = _routePlanRevision;
    _pendingVariant = variant;
    notifyListeners();
    final ready = await (_variantRequests[variant] ??
        _calculateVariant(variant, revision));
    if (_disposed ||
        revision != _routePlanRevision ||
        selection != _selectionRevision) return false;
    _pendingVariant = null;
    if (ready) {
      _routeVariantOverride = variant;
      route = _variants[variant]!;
      _routeStreamController.add(route);
    } else {
      _displayErrorMsg(
          'Die gewählte Route ist derzeit nicht verfügbar. Bitte erneut versuchen.');
    }
    notifyListeners();
    return ready;
  }

  Future<bool> _switchRouteVariantDuringNavigation(RouteVariant variant) async {
    final selection = ++_selectionRevision;
    _pendingVariant = null;
    if (selectedRouteVariant == variant) {
      notifyListeners();
      return false;
    }
    final targetDestination = destination;
    if (targetDestination == null) return false;

    routeStart = null;
    if (_lastPassedWaypointIndex >= 0) {
      final passedCount =
          (_lastPassedWaypointIndex + 1).clamp(0, waypoints.length).toInt();
      waypoints.removeRange(0, passedCount);
    }
    _lastPassedWaypointIndex = -1;

    final revision = ++_routePlanRevision;
    final activeVariant = selectedRouteVariant;
    final activeRoute = route;
    _variants.clear();
    _variantRequests.clear();
    _variantCoordinates = null;
    _variantStartHeading = null;
    if (activeRoute.state == MapRouteState.SHOWN && activeRoute.route != null) {
      _variants[activeVariant] = activeRoute;
    }
    _pendingVariant = variant;
    notifyListeners();

    Position? from;
    try {
      from = await resolveRouteStartPosition()
          .timeout(const Duration(seconds: 16));
    } catch (error, stackTrace) {
      log.w('Resolving variant start failed',
          error: error, stackTrace: stackTrace);
    }
    if (_disposed ||
        revision != _routePlanRevision ||
        selection != _selectionRevision ||
        destination != targetDestination) {
      return false;
    }
    if (from == null) {
      _pendingVariant = null;
      _displayErrorMsg(
          'Keine Route, da kein aktueller Standort als Start vorhanden');
      notifyListeners();
      return false;
    }
    _variantCoordinates = List.unmodifiable([
      LatLng(from.latitude, from.longitude),
      ...waypoints.map((place) => place.latLng),
      targetDestination.latLng,
    ]);

    final ready = await _calculateVariant(variant, revision);
    if (_disposed ||
        revision != _routePlanRevision ||
        selection != _selectionRevision) {
      return false;
    }
    _pendingVariant = null;
    if (!ready) {
      _displayErrorMsg(
          'Die gewählte Route ist derzeit nicht verfügbar. Bitte erneut versuchen.');
      notifyListeners();
      return false;
    }

    _routeVariantOverride = variant;
    route = _variants[variant]!;
    _routeStreamController.add(route);
    notifyListeners();
    return true;
  }

  void _clearTemporaryShortestRoute() {
    _routeVariantOverride = null;
    _invalidateVariants();
  }

  void _invalidateVariants() {
    _selectionRevision++;
    _pendingVariant = null;
    _variants.clear();
    _variantRequests.clear();
    _variantCoordinates = null;
    _variantStartHeading = null;
  }

  void setShortestRouteEnabled(bool enabled) {
    final routingMode =
        enabled ? RoutingMode.bRouterEverywhere : RoutingMode.automatic;
    final profile = enabled ? BRouterProfile.shortest : BRouterProfile.trekking;
    if (_routingMode == routingMode && _bRouterProfile == profile) return;
    _routingPreferencesEdited = true;
    _routingMode = routingMode;
    _bRouterProfile = profile;
    _routeRecommendation =
        enabled ? RouteRecommendation.shortest : RouteRecommendation.standard;
    notifyListeners();
    _warmUpChangedRouteType();
    Future.wait([
      _settingsStore.saveRoutingMode(routingMode),
      _settingsStore.saveBRouterProfile(profile),
      _settingsStore.saveRouteRecommendation(_routeRecommendation),
    ]).catchError((Object e, StackTrace st) {
      log.e(
        'Failed to save shortest route setting',
        error: e,
        stackTrace: st,
      );
      return <void>[];
    });
    if (destination != null) {
      unawaited(_requestRoute());
    }
  }

  void setRouteRecommendation(RouteRecommendation recommendation) {
    final (routingMode, profile) = switch (recommendation) {
      RouteRecommendation.standard ||
      RouteRecommendation.discovery ||
      RouteRecommendation.hotWeather =>
        (RoutingMode.automatic, BRouterProfile.trekking),
      RouteRecommendation.trekking => (
          RoutingMode.bRouterEverywhere,
          BRouterProfile.trekking
        ),
      RouteRecommendation.roadBike => (
          RoutingMode.bRouterEverywhere,
          BRouterProfile.fastBike
        ),
      RouteRecommendation.shortest => (
          RoutingMode.bRouterEverywhere,
          BRouterProfile.shortest
        ),
      RouteRecommendation.aloneAfterDark || RouteRecommendation.snowAndMud => (
          RoutingMode.bRouterEverywhere,
          BRouterProfile.fastBike
        ),
    };
    if (_routeRecommendation == recommendation &&
        _routingMode == routingMode &&
        _bRouterProfile == profile) {
      return;
    }
    _routingPreferencesEdited = true;
    _clearTemporaryShortestRoute();
    _routeRecommendation = recommendation;
    _routingMode = routingMode;
    _bRouterProfile = profile;
    notifyListeners();
    _warmUpChangedRouteType();
    Future.wait([
      _settingsStore.saveRouteRecommendation(recommendation),
      _settingsStore.saveRoutingMode(routingMode),
      _settingsStore.saveBRouterProfile(profile),
    ]).catchError((Object e, StackTrace st) {
      log.e('Failed to save route recommendation', error: e, stackTrace: st);
      return <void>[];
    });
    if (destination != null) unawaited(_requestRoute());
  }

  Place? destinationForStreet(StreetDetails details) {
    var location = details.routeLocation;
    if (location == null) {
      final id = streetDetailsFeatureId(details);
      final lines = _polylinesGesamtnetz.where((line) =>
          identical(line.details, details) ||
          (id != null && streetDetailsFeatureId(line.details) == id));
      location = secretTipLocationFromGeometry({
        'type': 'MultiLineString',
        'coordinates': [
          for (final line in lines)
            [
              for (final point in line.points ?? <LatLng>[])
                [point.longitude, point.latitude]
            ]
        ],
      });
    }
    return location == null
        ? null
        : Place(details.name ?? details.munichwaysName, location);
  }

  /// Details prepare the normal Start preview; history is written only after
  /// a successful explicit navigation start, never during route calculation.
  Future<bool> previewDetailDestination(Place place) {
    final ready = setDestinationAndCalculateRoute(place);
    _detailDestinationToRemember = place;
    return ready;
  }

  void onTap(StreetDetails? details) {
    log.d(details);
    showStreetDetailsController.add(details);
  }

  /// MapLibre: call from [MapLibreMap.onCameraMove] with the camera target.
  void onMapCenterChanged(LatLng center) {
    if (destination != null) {
      bearing = Geolocator.bearingBetween(
        center.latitude,
        center.longitude,
        destination!.latLng.latitude,
        destination!.latLng.longitude,
      );
      bearing = (bearing! + 360) % 360;
      // notifyListeners() intentionally omitted: bearing is not consumed by any
      // widget, so rebuilding the Consumer tree on every camera frame (60fps)
      // would cause overheating and jank with no visible benefit.
    }
  }

  /// Called when the user touches the map and breaks camera following.
  void onUserStoppedFollowingLocation() {
    if (navigationActive &&
        locationState == LocationState.FOLLOW_AND_ROTATE_MAP) {
      _mapInspectionTilt = _map3dEnabled ? navigationTilt : 0;
    }
    if (locationState == LocationState.FOLLOW ||
        locationState == LocationState.FOLLOW_AND_ROTATE_MAP) {
      locationState = LocationState.DISPLAY;
      notifyListeners();
    }
  }

  void setDestination(Place? place) {
    _detailDestinationToRemember = null;
    if (place == null) {
      return;
    }
    if (locationState == LocationState.FOLLOW ||
        locationState == LocationState.FOLLOW_AND_ROTATE_MAP) {
      locationState = LocationState.DISPLAY;
    }
    routeStart = null;
    waypoints.clear();
    selectedSavedRoute = null;
    _clearTemporaryShortestRoute();
    _lastPassedWaypointIndex = -1;
    _routePlanRevision++;
    _originalRoute = false;
    this.destination = place;
    // A new destination prepares a new route. Navigation must be started
    // explicitly so tracking and guidance are initialized for that route.
    _navigationState = _NavigationState.idle;
    notifyListeners();
    _destinationStreamController.add(place);

    unawaited(_requestRoute());
  }

  /// Sets a new destination and completes once its route calculation finishes.
  /// Used by deliberate quick actions that should enter navigation immediately.
  Future<bool> setDestinationAndCalculateRoute(Place place) {
    _detailDestinationToRemember = null;
    if (locationState == LocationState.FOLLOW ||
        locationState == LocationState.FOLLOW_AND_ROTATE_MAP) {
      locationState = LocationState.DISPLAY;
    }
    routeStart = null;
    waypoints.clear();
    selectedSavedRoute = null;
    _clearTemporaryShortestRoute();
    _lastPassedWaypointIndex = -1;
    _routePlanRevision++;
    _originalRoute = false;
    destination = place;
    _navigationState = _NavigationState.idle;
    notifyListeners();
    _destinationStreamController.add(place);
    return _requestRoute();
  }

  /// Applies the optional route-planning stops in one update.
  ///
  /// A null [start] keeps the established default of using the current GPS
  /// position. The regular destination search clears these options again.
  void setRoutePlan({
    required Place? start,
    required List<Place> stops,
    required Place destination,
  }) {
    if (_originalRoute) selectedSavedRoute = null;
    _originalRoute = false;
    final wasNavigating = navigationStarted;
    if (!wasNavigating &&
        this.destination != null &&
        this.destination != destination) {
      _clearTemporaryShortestRoute();
    }
    if (!wasNavigating &&
        (locationState == LocationState.FOLLOW ||
            locationState == LocationState.FOLLOW_AND_ROTATE_MAP)) {
      locationState = LocationState.DISPLAY;
    }
    routeStart = wasNavigating ? null : start;
    waypoints
      ..clear()
      ..addAll(stops);
    _lastPassedWaypointIndex = -1;
    this.destination = destination;
    _routePlanRevision++;
    notifyListeners();
    _destinationStreamController.add(destination);
    unawaited(_requestRoute());
  }

  void setSavedRoutePlan(SavedRoute route) {
    if (route.snapshotId != null && route.snapshot == null) {
      final revision = _routePlanRevision;
      final selection = ++_selectionRevision;
      _pendingVariant = null;
      unawaited(_snapshotStore.loadSnapshot(route).then((loaded) {
        if (!_disposed &&
            revision == _routePlanRevision &&
            selection == _selectionRevision) setSavedRoutePlan(loaded);
      }).catchError((Object _) {
        if (!_disposed &&
            revision == _routePlanRevision &&
            selection == _selectionRevision)
          _displayErrorMsg(
              'Gespeicherte Originalstrecke konnte nicht geladen werden.');
      }));
      return;
    }
    final snapshot = route.snapshot;
    if (snapshot != null) {
      _clearTemporaryShortestRoute();
      _routePlanRevision++;
      _selectionRevision++;
      _invalidateVariants();
      _originalRoute = true;
      _routeVariantOverride = RouteVariant.values
          .where((v) => v.name == snapshot.native?['variant'])
          .firstOrNull;
      _navigationState = _NavigationState.idle;
      if (locationState != LocationState.NOT_AVAILABLE)
        locationState = LocationState.DISPLAY;
      routeStart = snapshot.plan.first;
      waypoints
        ..clear()
        ..addAll(snapshot.plan.sublist(1, snapshot.plan.length - 1));
      destination = snapshot.plan.last;
      _lastPassedWaypointIndex = -1;
      selectedSavedRoute = route;
      this.route = MapRoute(snapshot.route, MapRouteState.SHOWN);
      _destinationStreamController.add(destination!);
      _routeStreamController.add(this.route);
      notifyListeners();
      return;
    }
    _originalRoute = false;
    _clearTemporaryShortestRoute();
    selectedSavedRoute = route;
    setRoutePlan(
      start: route.start,
      stops: route.stops,
      destination: route.destination,
    );
  }

  void markRouteSaved(SavedRoute route) {
    selectedSavedRoute = route;
  }

  void clearDestination() {
    _detailDestinationToRemember = null;
    resetMapInspectionTilt();
    // Drop any in-flight route so a late response cannot repopulate the map.
    _originalRoute = false;
    this.destination = null;
    routeStart = null;
    waypoints.clear();
    selectedSavedRoute = null;
    _clearTemporaryShortestRoute();
    _lastPassedWaypointIndex = -1;
    _routePlanRevision++;
    _navigationState = _NavigationState.idle;
    notifyListeners();

    _clearRoute();
  }

  /// Recalculates the route from the current location to the current destination.
  Future<bool> refreshRoute({Position? startPosition}) async =>
      await recalculateRoute(startPosition: startPosition) ==
      RouteRecalculation.updated;

  /// Recalculates the route and reports why no new route was applied.
  ///
  /// During navigation the shown route, including an imported original
  /// route, stays active until a new route has been calculated. A failed
  /// attempt restores the previous plan so guidance can continue on it.
  ///
  /// During navigation, [startPosition] should be the fresh navigation fix.
  /// Without it a separate one-shot request may return a coarse or cached
  /// location, e.g. from before turning, beside the cycle path.
  ///
  /// [urgent] marks an automatic recalculation while riding off the route; it
  /// uses the shorter routing budgets, see [RoutingService.route].
  ///
  /// [startHeading] is the confirmed travel direction at [startPosition]. It
  /// is ignored without [startPosition], since a one-shot fix may be older.
  Future<RouteRecalculation> recalculateRoute(
      {Position? startPosition,
      bool urgent = false,
      RouteStartHeading? startHeading}) async {
    if (destination == null) return RouteRecalculation.superseded;
    final keepShownRoute = navigationStarted;
    final previousRoute = route;
    final previousStart = routeStart;
    final previousStops = List<Place>.of(waypoints);
    final previousPassedWaypointIndex = _lastPassedWaypointIndex;
    final wasOriginalRoute = _originalRoute;
    // Manual refresh deliberately leaves original-route mode. The stored
    // snapshot remains immutable and can still be opened again.
    _originalRoute = false;
    if (keepShownRoute) {
      routeStart = null;
      if (_lastPassedWaypointIndex >= 0) {
        final passedCount =
            (_lastPassedWaypointIndex + 1).clamp(0, waypoints.length).toInt();
        waypoints.removeRange(0, passedCount);
      }
      _lastPassedWaypointIndex = -1;
      _routePlanRevision++;
    }
    // _requestRoute claims the next plan revision synchronously; any newer
    // plan change ends this pending state without waiting for the network.
    final revision = _routePlanRevision + 1;
    _recalculationRevision = revision;
    final ready = await _requestRoute(
        startPosition: startPosition,
        keepShownRoute: keepShownRoute,
        urgent: urgent,
        startHeading: startPosition == null ? null : startHeading);
    if (_recalculationRevision == revision) {
      _recalculationRevision = null;
      if (!_disposed) notifyListeners();
    }
    if (ready) return RouteRecalculation.updated;
    // A newer plan, variant or navigation end replaced this attempt.
    if (_disposed || revision != _routePlanRevision || destination == null) {
      return RouteRecalculation.superseded;
    }
    if (keepShownRoute) {
      // Waypoint names and progress must keep matching the retained route.
      routeStart = previousStart;
      waypoints
        ..clear()
        ..addAll(previousStops);
      _lastPassedWaypointIndex = previousPassedWaypointIndex;
      _originalRoute = wasOriginalRoute;
      route = previousRoute;
      _routePlanRevision++;
      _invalidateVariants();
      notifyListeners();
    }
    return RouteRecalculation.failed;
  }

  int? _recalculationRevision;

  /// Whether [recalculateRoute] is still working on the current plan, also
  /// while the previous route remains shown during navigation.
  bool get routeRecalculationPending =>
      _recalculationRevision == _routePlanRevision;

  /// Records the furthest intermediate stop reached during this navigation.
  ///
  /// Reaching a later stop also marks every earlier stop as obsolete. Stops
  /// that were passed at a distance remain pending and are kept on refresh.
  void updateWaypointProgress(
    LatLng position, {
    double reachedDistanceMeters = 35,
  }) {
    if (!navigationStarted || waypoints.isEmpty) return;
    for (var index = _lastPassedWaypointIndex + 1;
        index < waypoints.length;
        index++) {
      final waypoint = waypoints[index].latLng;
      final distance = Geolocator.distanceBetween(
        position.latitude,
        position.longitude,
        waypoint.latitude,
        waypoint.longitude,
      );
      if (distance <= reachedDistanceMeters) {
        _lastPassedWaypointIndex = index;
      }
    }
  }

  Future<bool> _requestRoute(
      {Position? startPosition,
      bool keepShownRoute = false,
      bool urgent = false,
      RouteStartHeading? startHeading}) async {
    if (_originalRoute) return false;
    final to = destination;
    if (to == null || _disposed) return false;
    // Every refresh has a new generation, including two overlapping GPS fixes.
    final revision = ++_routePlanRevision;
    _invalidateVariants();
    // Retain the usable plan and its pending comfort metadata during approach
    // calculation. The navigation start button already shows the pending work.
    if (!keepShownRoute) route = MapRoute(null, MapRouteState.LOADING);
    notifyListeners();
    // A trip without an explicit planner choice starts with the saved wish,
    // including when planning begins before settings restoration finishes.
    // Bound a stalled disk read; a late reply cannot change the active trip.
    if (_routeVariantOverride == null) {
      try {
        await _settingsLoaded.timeout(const Duration(seconds: 3));
      } on TimeoutException {
        log.w('Routing settings load timed out; using current preferences');
      }
    }
    if (_disposed || destination != to || revision != _routePlanRevision)
      return false;
    _routeVariantOverride ??= _preferredRouteVariant;
    final variant = selectedRouteVariant;
    final customStart = routeStart;
    final plannedStops = List<Place>.of(waypoints);
    Position? from = startPosition;
    if (customStart == null && from == null) {
      try {
        from = await resolveRouteStartPosition()
            .timeout(const Duration(seconds: 16));
      } catch (error, stackTrace) {
        // Even the cached-location fallback can fail or never reply. Finish
        // this attempt normally so automatic and manual retries can recover.
        log.w('Resolving route start failed',
            error: error, stackTrace: stackTrace);
      }
    }
    if (_disposed || destination != to || revision != _routePlanRevision)
      return false;
    if (customStart == null && from != null) {
      // Coordinate-free evidence for misplaced route starts.
      log.i('Route start: '
          '${startPosition != null ? 'navigation fix' : 'one-shot fix'}, '
          'accuracy ${from.accuracy.toStringAsFixed(0)} m, '
          'age ${DateTime.now().difference(from.timestamp).inMilliseconds} ms'
          '${startHeading != null ? ', heading $startHeading' : ''}');
    }
    if (customStart == null && from == null) {
      _displayErrorMsg(
          'Keine Route, da kein aktueller Standort als Start vorhanden');
      if (!keepShownRoute) route = MapRoute(null, MapRouteState.ERROR);
      notifyListeners();
      return false;
    }
    // A custom start is not where the rider is heading from.
    _variantStartHeading = customStart == null ? startHeading : null;
    _variantCoordinates = List.unmodifiable([
      customStart?.latLng ?? LatLng(from!.latitude, from.longitude),
      ...plannedStops.map((place) => place.latLng),
      to.latLng,
    ]);
    final ready = await _calculateVariant(variant, revision,
        activate: true,
        keepShownRouteOnFailure: keepShownRoute,
        urgent: urgent);
    if (_disposed || revision != _routePlanRevision) return false;
    // Preload comparisons while planning, after the selected route is usable.
    // Navigation switches always recalculate from live GPS; preloading both
    // alternatives on every reroute only creates work that cannot be reused.
    if (ready &&
        !navigationStarted &&
        canSelectTemporaryShortestRoute &&
        _routingService.supportsVariants) {
      for (final alternative in [
        RouteVariant.direct,
        RouteVariant.standard,
        RouteVariant.discovery
      ]) {
        if (alternative != variant &&
            (alternative != RouteVariant.discovery ||
                _routingService.supportsDiscovery)) {
          unawaited(_calculateVariant(alternative, revision));
        }
      }
    }
    return ready;
  }

  Future<bool> _calculateVariant(RouteVariant variant, int revision,
      {bool activate = false,
      bool keepShownRouteOnFailure = false,
      bool urgent = false}) {
    final cached = _variants[variant];
    if (cached?.state == MapRouteState.SHOWN) return Future.value(true);
    final pending = _variantRequests[variant];
    if (pending != null) return pending;
    final coordinates = _variantCoordinates;
    final startHeading = _variantStartHeading;
    if (coordinates == null) return Future.value(false);
    final target = MapRoute(null, MapRouteState.LOADING);
    _variants[variant] = target;
    bool isCurrent() =>
        !_disposed &&
        destination != null &&
        revision == _routePlanRevision &&
        identical(_variants[variant], target);
    final request = () async {
      try {
        final value = await _routingService.route(coordinates,
            mode: variant == RouteVariant.discovery
                ? RoutingMode.automatic
                : _routingMode,
            bRouterProfile: _bRouterProfile,
            direct: variant == RouteVariant.direct,
            discovery: variant == RouteVariant.discovery,
            urgent: urgent,
            startHeading: startHeading);
        if (!isCurrent()) return false;
        target.route = value;
        target.state = MapRouteState.SHOWN;
        target.comfortState = value.comfort == null
            ? RouteComfortState.unavailable
            : RouteComfortState.ready;
        if (activate && selectedRouteVariant == variant) {
          route = target;
          _routeStreamController.add(route);
        }
        notifyListeners();
        unawaited(_loadRouteComfort(target));
        return true;
      } catch (error, stackTrace) {
        if (!isCurrent()) return false;
        target.state = MapRouteState.ERROR;
        if (activate && selectedRouteVariant == variant) {
          if (!keepShownRouteOnFailure) route = target;
          _displayErrorMsg(routeErrorMessage(error));
        } else {
          log.i('Alternative route unavailable',
              error: error, stackTrace: stackTrace);
        }
        notifyListeners();
        return false;
      } finally {
        if (isCurrent()) _variantRequests.remove(variant);
      }
    }();
    _variantRequests[variant] = request;
    notifyListeners();
    return request;
  }

  Future<void> retryRouteComfort({bool? direct, RouteVariant? variant}) async {
    final target = variant != null
        ? _variants[variant]
        : direct == null
            ? route
            : routeVariant(direct);
    if (target == null || target.comfortState != RouteComfortState.error)
      return;
    await _loadRouteComfort(target);
  }

  Future<void> _loadRouteComfort(MapRoute target) async {
    final cycleRoute = target.route;
    // A navigation switch retains the active route while calculating the new
    // variant. Its metadata may still complete even across a plan revision.
    // Identity checks reject results for routes that are no longer retained.
    bool isCurrent() =>
        !_disposed &&
        (identical(route, target) ||
            _variants.values.any((value) => identical(value, target))) &&
        identical(target.route, cycleRoute) &&
        destination != null &&
        target.state == MapRouteState.SHOWN;

    if (!isCurrent() ||
        cycleRoute == null ||
        cycleRoute.comfort != null ||
        target.comfortState == RouteComfortState.loading ||
        !_routingService.canAnalyzeComfort(cycleRoute)) {
      return;
    }
    target.comfortState = RouteComfortState.loading;
    notifyListeners();
    try {
      final comfort = await _routingService.analyzeComfort(cycleRoute);
      if (!isCurrent()) return;
      // Preserve navigation identity and do not emit routeStream: both voice
      // progress and the overview camera treat that as a route replacement.
      cycleRoute.comfort = comfort;
      target.comfortState = RouteComfortState.ready;
    } catch (error, stackTrace) {
      if (!isCurrent()) return;
      log.i('Optional route comfort unavailable',
          error: error, stackTrace: stackTrace);
      target.comfortState = RouteComfortState.error;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    removeListener(_synchronizeScreenAwake);
    _screenAwake.dispose();
    _invalidateVariants();
    super.dispose();
  }

  void _clearRoute() {
    this.route = MapRoute(null, MapRouteState.NO_ROUTE);
    notifyListeners();
  }
}

/// Outcome of [MapScreenViewModel.recalculateRoute].
enum RouteRecalculation {
  /// A new route is shown.
  updated,

  /// The calculation failed; the previous route and plan remain active.
  failed,

  /// A newer plan or navigation change replaced this attempt.
  superseded,
}

enum LocationState {
  NOT_AVAILABLE, // due to missing permission or support of hardware
  DISPLAY, // display current location on map
  FOLLOW, //move map along current location
  FOLLOW_AND_ROTATE_MAP //move map along current location and rotate map in direction user is heading
}
