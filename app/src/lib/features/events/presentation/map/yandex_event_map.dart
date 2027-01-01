import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yandex_maps_mapkit_lite/image.dart' as map_image;
import 'package:yandex_maps_mapkit_lite/mapkit.dart' as ya;
import 'package:yandex_maps_mapkit_lite/mapkit_factory.dart';
import 'package:yandex_maps_mapkit_lite/yandex_map.dart';

import '../../../../core/platform/device_location.dart';
import '../../domain/event_repository.dart';
import '../discovery_options.dart';
import 'event_map_surface.dart';
import 'map_cover_media.dart';
import 'map_marker_icon.dart';
import 'map_user_dot.dart';

class YandexEventMap extends ConsumerStatefulWidget {
  const YandexEventMap({
    super.key,
    required this.surface,
    required this.userLocation,
  });

  final MapSurfaceState surface;
  final ValueListenable<DeviceCoordinates?> userLocation;

  @override
  ConsumerState<YandexEventMap> createState() => _YandexEventMapState();
}

typedef _MarkerPaint = ({
  MapMarkerAppearance appearance,
  Uint8List? bytes,
  double pixelRatio,
});

class _YandexEventMapState extends ConsumerState<YandexEventMap>
    with WidgetsBindingObserver
    implements
        ya.MapCameraListener,
        ya.MapInputListener,
        ya.MapObjectTapListener,
        ya.MapSizeChangedListener {
  ya.MapWindow? _window;
  ya.MapObjectCollection? _markers;
  ya.MapObjectCollection? _userLocationLayer;
  ya.PlacemarkMapObject? _userPlacemark;
  DeviceCoordinates? _shownUserPosition;
  ({MapUserDotStyle style, double pixelRatio})? _userDotPaint;
  map_image.ImageProvider? _userDotImage;
  final _objects = <String, ya.PlacemarkMapObject>{};
  var _visible = <String, EventMarker>{};
  final _lastPaint = <String, _MarkerPaint>{};
  final _markerPoses = <String, MapMarkerPose>{};
  Map<String, MarkerPath> _activePaths = const {};
  final _images = <_MarkerPaint, map_image.ImageProvider>{};
  final _coverSubscriptions =
      <String, ProviderSubscription<AsyncValue<Uint8List?>>>{};
  final _coverIds = <String, List<String>>{};
  final _zIndices = <String, double>{};
  bool _interactive = false;
  Brightness? _mapBrightness;
  (ColorScheme, double)? _markerTheme;
  bool _started = false;
  bool _viewportScheduled = false;
  bool _publishSettled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.surface.cameraTarget.addListener(_move);
    widget.userLocation.addListener(_renderUserLocation);
    widget.surface.markerMotion.addListener(_applyMarkerMotion);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _interactive = TickerMode.valuesOf(context).enabled;
    final window = _window;
    final bottom = MediaQuery.paddingOf(context).bottom;
    if (window != null && window.isValid()) _placeLogo(window.map, bottom);
    _renderUserLocation();
    final theme = (
      Theme.of(context).colorScheme,
      MediaQuery.devicePixelRatioOf(context),
    );
    if (_markerTheme != theme) {
      _markerTheme = theme;
      _renderMarkers();
    }
    _updateLifecycle();
  }

  @override
  void didUpdateWidget(covariant YandexEventMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.surface;
    final next = widget.surface;
    if (old.markers != next.markers ||
        old.markerStyles != next.markerStyles ||
        old.markerMotion != next.markerMotion) {
      _renderMarkers(previous: old);
    } else if (old.selectedMarkerId != next.selectedMarkerId) {
      for (final id in [old.selectedMarkerId, next.selectedMarkerId]) {
        final marker = _visible[id];
        if (marker != null) _updateMarker(marker);
      }
    }
    if (oldWidget.surface.markerMotion != widget.surface.markerMotion) {
      oldWidget.surface.markerMotion.removeListener(_applyMarkerMotion);
      widget.surface.markerMotion.addListener(_applyMarkerMotion);
    }
    if (oldWidget.surface.holdingPreview != widget.surface.holdingPreview) {
      final window = _window;
      if (window != null && window.isValid()) _syncMapGestures(window.map);
    }
    if (oldWidget.userLocation != widget.userLocation) {
      oldWidget.userLocation.removeListener(_renderUserLocation);
      widget.userLocation.addListener(_renderUserLocation);
      _renderUserLocation();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _updateLifecycle();

  void _updateLifecycle() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final next =
        _interactive &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed);
    if (next == _started) return;
    _started = next;
    if (next) {
      mapkit.onStart();
      _scheduleViewport(settled: true);
    } else {
      mapkit.onStop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.surface.cameraTarget.removeListener(_move);
    widget.surface.markerMotion.removeListener(_applyMarkerMotion);
    widget.userLocation.removeListener(_renderUserLocation);
    final window = _window;
    if (window != null && window.isValid()) {
      window.removeSizeChangedListener(this);
      window.map
        ..removeCameraListener(this)
        ..removeInputListener(this);
    }
    if (_started) mapkit.onStop();
    super.dispose();
  }

  void _onCreated(ya.MapWindow window) {
    if (!mounted) return;
    _window = window;
    _mapBrightness = null;
    final map = window.map;
    map
      ..tiltGesturesEnabled = false
      ..poiLimit = 12
      ..set2DMode(true)
      ..setMapStyle('[{"elements":"geometry","stylers":{"saturation":-0.35}}]')
      ..addCameraListener(this)
      ..addInputListener(this);
    _syncMapGestures(map);
    _placeLogo(map, MediaQuery.paddingOf(context).bottom);
    window.addSizeChangedListener(this);
    _objects.clear();
    _visible.clear();
    _lastPaint.clear();
    _zIndices.clear();
    _markerPoses.clear();
    _activePaths = const {};
    _markers = map.mapObjects.addCollection();
    _userLocationLayer = map.mapObjects.addCollection()..zIndex = 3;
    _userPlacemark = null;
    _shownUserPosition = null;
    _renderUserLocation();
    map.move(_cameraPosition(widget.surface.initialCamera));
    if (widget.surface.cameraTarget.value != null) _move();
    _renderMarkers();
    _scheduleViewport(settled: true);
  }

  void _syncMapGestures(ya.Map map) {
    final enabled = !widget.surface.holdingPreview;
    map
      ..rotateGesturesEnabled = enabled
      ..scrollGesturesEnabled = enabled
      ..zoomGesturesEnabled = enabled;
  }

  void _placeLogo(ya.Map map, double bottom) {
    map.logo
      ..setAlignment(
        const ya.LogoAlignment(
          ya.LogoHorizontalAlignment.Right,
          ya.LogoVerticalAlignment.Bottom,
        ),
      )
      ..setPadding(
        ya.LogoPadding(
          horizontalPadding: 16,
          verticalPadding: 12 + bottom.round(),
        ),
      );
  }

  ya.CameraPosition _cameraPosition(
    MapCameraTarget target, {
    double azimuth = 0,
  }) => ya.CameraPosition(
    ya.Point(
      latitude: target.center.latitude,
      longitude: target.center.longitude,
    ),
    zoom: target.zoom,
    azimuth: azimuth,
    tilt: 0,
  );

  void _move() {
    final window = _window;
    final target = widget.surface.cameraTarget.value;
    if (window == null || !window.isValid() || target == null) return;
    final map = window.map;
    final azimuth = map.cameraPosition.azimuth;
    var position = _cameraPosition(target, azimuth: azimuth);
    final bounds = target.bounds;
    if (bounds != null &&
        bounds.west < bounds.east &&
        bounds.south < bounds.north) {
      final geometry = ya.Geometry.fromBoundingBox(
        ya.BoundingBox(
          ya.Point(latitude: bounds.south, longitude: bounds.west),
          ya.Point(latitude: bounds.north, longitude: bounds.east),
        ),
      );
      final fitted = map.cameraPositionForGeometry(
        geometry,
        azimuth: azimuth,
        tilt: 0,
      );
      if (fitted.zoom > target.zoom) {
        position = ya.CameraPosition(
          fitted.target,
          zoom: math.min(fitted.zoom, maxEventMapZoom),
          azimuth: azimuth,
          tilt: 0,
        );
      }
    }
    map.move(
      position,
      animation: switch (target.animated) {
        true => const ya.Animation(
          type: ya.AnimationType.Smooth,
          duration:
              mapCameraAnimationMilliseconds / Duration.millisecondsPerSecond,
        ),
        false => const ya.Animation(),
        null => const ya.Animation(duration: .3),
      },
    );
  }

  @override
  void onCameraPositionChanged(
    ya.Map map,
    ya.CameraPosition cameraPosition,
    ya.CameraUpdateReason cameraUpdateReason,
    bool finished,
  ) {
    _scheduleViewport(settled: finished);
  }

  @override
  void onMapWindowSizeChanged(ya.MapWindow window, int width, int height) {
    if (width > 0 && height > 0) _scheduleViewport(settled: true);
  }

  void _scheduleViewport({required bool settled}) {
    _publishSettled = settled;
    if (_viewportScheduled) return;
    _viewportScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _viewportScheduled = false;
      final window = _window;
      if (!mounted ||
          !_started ||
          window == null ||
          !window.isValid() ||
          window.width() <= 0 ||
          window.height() <= 0) {
        return;
      }
      final map = window.map;
      final camera = map.cameraPosition;
      final bounds = ya.VisibleRegionUtils.getBounds(map.visibleRegion);
      final viewport = (
        west: normalizeLongitude(bounds.southWest.longitude),
        east: normalizeLongitude(bounds.northEast.longitude),
        south: bounds.southWest.latitude.clamp(-90.0, 90.0),
        north: bounds.northEast.latitude.clamp(-90.0, 90.0),
        latitude: camera.target.latitude,
        longitude: normalizeLongitude(camera.target.longitude),
        zoom: camera.zoom,
      );
      widget.surface.onCameraFrame(viewport, _offsetFromCenter);
      if (_publishSettled) widget.surface.onViewport(viewport);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void onMapTap(ya.Map map, ya.Point point) {
    if (!widget.surface.holdingPreview) widget.surface.onMapTap();
  }

  @override
  void onMapLongTap(ya.Map map, ya.Point point) {}

  EventMarker? _hitTestMarker(Offset position) {
    final window = _window;
    if (window == null || !window.isValid()) return null;

    final scale = window.scaleFactor;
    if (scale <= 0) return null;
    return nearestHoldMarker(widget.surface, position, mapMarkerSize / 2, (
      marker,
    ) {
      final pose =
          widget.surface.markerMotion.value.poseFor(marker.id) ??
          markerPose(marker);
      return _project(window, scale, (
        latitude: pose.latitude,
        longitude: pose.longitude,
      ));
    });
  }

  GeoPoint? _pointAt(Offset position) {
    final window = _window;
    if (window == null || !window.isValid()) return null;
    final scale = window.scaleFactor;
    if (scale <= 0) return null;
    final point = window.screenToWorld(
      ya.ScreenPoint(x: position.dx * scale, y: position.dy * scale),
    );
    return point == null
        ? null
        : (
            latitude: point.latitude,
            longitude: normalizeLongitude(point.longitude),
          );
  }

  Offset? _offsetFromCenter(GeoPoint point) {
    final window = _window;
    if (!mounted || window == null || !window.isValid()) return null;
    final scale = window.scaleFactor;
    if (scale <= 0) return null;
    final position = _project(window, scale, point);
    if (position == null) return null;
    final center = window.map.cameraPosition.target;
    final projectedCenter = _project(window, scale, (
      latitude: center.latitude,
      longitude: center.longitude,
    ));
    return projectedCenter == null ? null : position - projectedCenter;
  }

  Offset? _project(ya.MapWindow window, double scale, GeoPoint coords) {
    final point = window.worldToScreen(
      ya.Point(latitude: coords.latitude, longitude: coords.longitude),
    );
    return point == null ? null : Offset(point.x / scale, point.y / scale);
  }

  @override
  bool onMapObjectTap(ya.MapObject object, ya.Point point) {
    final marker = _visible[object.userData];
    if (marker == null) return false;
    if (!widget.surface.holdingPreview) widget.surface.onMarkerTap(marker);
    return true;
  }

  void _renderUserLocation() {
    final layer = _userLocationLayer;
    if (layer == null || !layer.isValid()) return;

    final position = widget.userLocation.value;
    final previous = _userPlacemark;
    if (position == null) {
      if (previous != null) layer.remove(previous);
      _userPlacemark = null;
      _shownUserPosition = null;
      return;
    }

    final paint = (
      style: mapUserDotStyle(Theme.of(context).colorScheme),
      pixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
    final needsImage = _userDotPaint != paint;
    if (needsImage) {
      _userDotPaint = paint;
      _userDotImage = map_image.ImageProvider(
        () => drawNativeUserDot(paint.style, pixelRatio: paint.pixelRatio),
      );
    }
    final marker = _userPlacemark ??= layer.addPlacemark();
    if (previous == null || needsImage) marker.setIcon(_userDotImage!);
    if (_shownUserPosition != position) {
      marker.geometry = ya.Point(
        latitude: position.latitude,
        longitude: position.longitude,
      );
      _shownUserPosition = position;
    }
  }

  void _renderMarkers({MapSurfaceState? previous}) {
    final collection = _markers;
    if (collection == null || !collection.isValid()) return;
    final theme = Theme.of(context);
    if (previous?.markerStyles != widget.surface.markerStyles) _syncCovers();
    if (_mapBrightness != theme.brightness) {
      _mapBrightness = theme.brightness;
      _window!.map.nightModeEnabled = theme.brightness == Brightness.dark;
    }
    final surface = widget.surface;
    final motion = surface.markerMotion.value;
    final oldVisible = _visible;
    _visible = {for (final marker in surface.markers) marker.id: marker};
    for (final id
        in _objects.keys
            .where(
              (id) =>
                  !_visible.containsKey(id) && !motion.exiting.containsKey(id),
            )
            .toList()) {
      _removeMarker(collection, id);
    }
    for (final exit in motion.exiting.values) {
      if (!_visible.containsKey(exit.marker.id)) _updateMarker(exit.marker);
    }
    for (final marker in surface.markers) {
      final id = marker.id;
      if (previous != null &&
          oldVisible[id] == marker &&
          previous.markerStyles[id] == surface.markerStyles[id] &&
          (previous.selectedMarkerId == id) ==
              (surface.selectedMarkerId == id) &&
          !_activePaths.containsKey(id) &&
          !motion.paths.containsKey(id)) {
        continue;
      }
      _updateMarker(marker);
    }
    _activePaths = motion.paths;
  }

  void _updateMarker(EventMarker marker) {
    final collection = _markers;
    if (collection == null) return;
    final surface = widget.surface;
    final motion = surface.markerMotion.value;
    final id = marker.id;
    final active = _visible.containsKey(id);
    final object = _objects.putIfAbsent(
      id,
      () => collection.addPlacemark()
        ..userData = id
        ..addTapListener(this),
    );
    _setMarkerPose(id, object, motion.poseFor(id) ?? markerPose(marker));
    final selected = active && id == surface.selectedMarkerId;
    final z = active ? (selected ? 2.0 : 1.0) : 0.0;
    if (_zIndices[id] != z) {
      object.zIndex = z;
      _zIndices[id] = z;
    }
    if (!active && _lastPaint.containsKey(id)) return;
    final style = active ? surface.markerStyles[id] : motion.exiting[id]?.style;
    _setIcon(id, object, (
      appearance: markerAppearance(
        _markerTheme!.$1,
        marker,
        style,
        selected: selected,
      ),
      bytes: _coverSubscriptions[style?.imageUrl]?.read().asData?.value,
      pixelRatio: _markerTheme!.$2,
    ));
  }

  // One subscription per URL, even when several markers share the cover.
  // Riverpod closes remaining manual subscriptions on widget disposal.
  void _syncCovers() {
    _coverIds.clear();
    for (final entry in widget.surface.markerStyles.entries) {
      final url = entry.value.imageUrl;
      if (url != null) (_coverIds[url] ??= []).add(entry.key);
    }
    for (final url
        in _coverSubscriptions.keys
            .where((url) => !_coverIds.containsKey(url))
            .toList()) {
      _coverSubscriptions.remove(url)!.close();
    }
    for (final url in _coverIds.keys) {
      _coverSubscriptions[url] ??= ref.listenManual(
        mapCoverMediaProvider(url),
        (_, next) {
          if (!mounted || _markers?.isValid() != true) return;
          for (final id in _coverIds[url] ?? const <String>[]) {
            final paint = _lastPaint[id];
            final object = _objects[id];
            if (paint == null || object == null) continue;
            _setIcon(id, object, (
              appearance: paint.appearance,
              bytes: next.asData?.value,
              pixelRatio: paint.pixelRatio,
            ));
          }
        },
      );
    }
  }

  void _setIcon(String id, ya.PlacemarkMapObject object, _MarkerPaint paint) {
    if (_lastPaint[id] == paint) return;
    final image =
        _images.remove(paint) ??
        map_image.ImageProvider(
          () => drawNativeMarker(
            paint.appearance,
            paint.bytes,
            pixelRatio: paint.pixelRatio,
          ),
        );
    _images[paint] = image;
    if (_images.length > 96) _images.remove(_images.keys.first);
    object.setIcon(image);
    _lastPaint[id] = paint;
  }

  void _applyMarkerMotion() {
    final collection = _markers;
    if (collection == null || !collection.isValid()) return;
    final motion = widget.surface.markerMotion.value;
    if (!identical(_activePaths, motion.paths)) {
      for (final id in _activePaths.keys) {
        if (motion.paths.containsKey(id)) continue;
        final object = _objects[id];
        if (object == null) continue;
        final marker = _visible[id];
        if (marker == null) {
          _removeMarker(collection, id);
        } else {
          _setMarkerPose(id, object, markerPose(marker));
        }
      }
      _activePaths = motion.paths;
    }
    for (final id in _activePaths.keys) {
      final object = _objects[id];
      if (object != null) _setMarkerPose(id, object, motion.poseFor(id)!);
    }
  }

  void _setMarkerPose(
    String id,
    ya.PlacemarkMapObject object,
    MapMarkerPose pose,
  ) {
    final previous = _markerPoses[id];
    if (previous?.latitude != pose.latitude ||
        previous?.longitude != pose.longitude) {
      object.geometry = ya.Point(
        latitude: pose.latitude,
        longitude: pose.longitude,
      );
    }
    if (previous?.opacity != pose.opacity) object.opacity = pose.opacity;
    _markerPoses[id] = pose;
  }

  void _removeMarker(ya.MapObjectCollection collection, String id) {
    collection.remove(_objects.remove(id)!);
    _markerPoses.remove(id);
    _lastPaint.remove(id);
    _zIndices.remove(id);
  }

  @override
  Widget build(BuildContext context) {
    return MapHoldDetector(
      hitTest: _hitTestMarker,
      pointAt: _pointAt,
      onMapHold: widget.surface.onMapHold,
      onMarkerHold: widget.surface.onMarkerHold,
      child: YandexMap(onMapCreated: _onCreated),
    );
  }
}
