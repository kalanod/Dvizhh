import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:yandex_maps_mapkit_lite/image.dart' as map_image;
import 'package:yandex_maps_mapkit_lite/mapkit.dart' as ya;
import 'package:yandex_maps_mapkit_lite/mapkit_factory.dart';
import 'package:yandex_maps_mapkit_lite/yandex_map.dart';

import '../../domain/event_repository.dart';
import 'event_map_surface.dart';

class YandexEventMap extends StatefulWidget {
  const YandexEventMap({super.key, required this.surface});

  final MapSurfaceState surface;

  @override
  State<YandexEventMap> createState() => _YandexEventMapState();
}

typedef _MarkerPaint = ({Color fill, Color ink, Color rim, String? count});

class _YandexEventMapState extends State<YandexEventMap>
    with WidgetsBindingObserver
    implements
        ya.MapCameraListener,
        ya.MapInputListener,
        ya.MapObjectTapListener,
        ya.MapSizeChangedListener {
  ya.MapWindow? _window;
  ya.MapObjectCollection? _markers;
  final _objects = <String, ya.PlacemarkMapObject>{};
  final _visible = <String, EventMarker>{};
  final _lastPaint = <String, _MarkerPaint>{};
  final _images = <_MarkerPaint, map_image.ImageProvider>{};
  bool _interactive = false;
  bool _started = false;
  bool _viewportScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.surface.cameraTarget.addListener(_move);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _interactive = TickerMode.valuesOf(context).enabled;
    _updateLifecycle();
    _renderMarkers();
  }

  @override
  void didUpdateWidget(covariant YandexEventMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.surface.markers, oldWidget.surface.markers) ||
        widget.surface.selectedMarkerId != oldWidget.surface.selectedMarkerId) {
      _renderMarkers();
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
      _scheduleViewport();
    } else {
      mapkit.onStop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.surface.cameraTarget.removeListener(_move);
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
    final map = window.map;
    map
      ..rotateGesturesEnabled = false
      ..tiltGesturesEnabled = false
      ..poiLimit = 12
      ..set2DMode(true)
      ..setMapStyle('[{"elements":"geometry","stylers":{"saturation":-0.35}}]')
      ..addCameraListener(this)
      ..addInputListener(this);
    map.logo
      ..setAlignment(
        const ya.LogoAlignment(
          ya.LogoHorizontalAlignment.Right,
          ya.LogoVerticalAlignment.Bottom,
        ),
      )
      ..setPadding(
        const ya.LogoPadding(horizontalPadding: 16, verticalPadding: 12),
      );
    window.addSizeChangedListener(this);
    _markers = map.mapObjects.addCollection();
    final target =
        widget.surface.cameraTarget.value ?? widget.surface.initialCamera;
    map.move(_cameraPosition(target));
    _renderMarkers();
    _scheduleViewport();
  }

  ya.CameraPosition _cameraPosition(MapCameraTarget target) =>
      ya.CameraPosition(
        ya.Point(
          latitude: target.center.latitude,
          longitude: target.center.longitude,
        ),
        zoom: target.zoom,
        azimuth: 0,
        tilt: 0,
      );

  void _move() {
    final window = _window;
    final target = widget.surface.cameraTarget.value;
    if (window == null || !window.isValid() || target == null) return;
    final map = window.map;
    var position = _cameraPosition(target);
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
        azimuth: 0,
        tilt: 0,
      );
      if (fitted.zoom > target.zoom) {
        position = ya.CameraPosition(
          fitted.target,
          zoom: math.min(fitted.zoom, maxEventMapZoom),
          azimuth: 0,
          tilt: 0,
        );
      }
    }
    map.move(position, animation: const ya.Animation(duration: 0.3));
  }

  @override
  void onCameraPositionChanged(
    ya.Map map,
    ya.CameraPosition cameraPosition,
    ya.CameraUpdateReason cameraUpdateReason,
    bool finished,
  ) {
    if (finished) _scheduleViewport();
  }

  @override
  void onMapWindowSizeChanged(ya.MapWindow window, int width, int height) {
    if (width > 0 && height > 0) _scheduleViewport();
  }

  void _scheduleViewport() {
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
      widget.surface.onViewport((
        west: normalizeLongitude(bounds.southWest.longitude),
        east: normalizeLongitude(bounds.northEast.longitude),
        south: bounds.southWest.latitude.clamp(-90.0, 90.0),
        north: bounds.northEast.latitude.clamp(-90.0, 90.0),
        latitude: camera.target.latitude,
        longitude: normalizeLongitude(camera.target.longitude),
        zoom: camera.zoom,
      ));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void onMapTap(ya.Map map, ya.Point point) => widget.surface.onMapTap();

  @override
  void onMapLongTap(ya.Map map, ya.Point point) {}

  @override
  bool onMapObjectTap(ya.MapObject object, ya.Point point) {
    final marker = _visible[object.userData];
    if (marker == null) return false;
    widget.surface.onMarkerTap(marker);
    return true;
  }

  void _renderMarkers() {
    final collection = _markers;
    if (collection == null || !collection.isValid()) return;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    _window!.map.nightModeEnabled = theme.brightness == Brightness.dark;
    final markers = {
      for (final marker in widget.surface.markers) marker.id: marker,
    };
    for (final id
        in _objects.keys.where((id) => !markers.containsKey(id)).toList()) {
      collection.remove(_objects.remove(id)!);
      _visible.remove(id);
      _lastPaint.remove(id);
    }
    for (final marker in markers.values) {
      final previous = _visible[marker.id];
      final object = _objects.putIfAbsent(
        marker.id,
        () => collection.addPlacemark()
          ..userData = marker.id
          ..addTapListener(this),
      );
      if (previous?.latitude != marker.latitude ||
          previous?.longitude != marker.longitude) {
        object.geometry = ya.Point(
          latitude: marker.latitude,
          longitude: marker.longitude,
        );
      }
      final selected = marker.id == widget.surface.selectedMarkerId;
      final paint = (
        fill: selected ? colors.tertiary : colors.primary,
        ink: selected ? colors.onTertiary : colors.onPrimary,
        rim: colors.surface,
        count: marker.eventId == null ? clusterCount(marker.count) : null,
      );
      if (_lastPaint[marker.id] != paint) {
        object.zIndex = selected ? 2 : 1;
        object.setIcon(
          _images.putIfAbsent(
            paint,
            () => map_image.ImageProvider(() => _drawMarker(paint)),
          ),
        );
        _lastPaint[marker.id] = paint;
      }
      _visible[marker.id] = marker;
    }
  }

  Future<ui.Image> _drawMarker(_MarkerPaint paint) async {
    const size = 48.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const center = Offset(size / 2, size / 2);
    canvas.drawCircle(
      center.translate(0, 2),
      21,
      Paint()..color = const Color(0x33000000),
    );
    canvas.drawCircle(center, 21, Paint()..color = paint.rim);
    canvas.drawCircle(center, 18.5, Paint()..color = paint.fill);

    final icon = Icons.place_rounded;
    final label = TextPainter(
      text: TextSpan(
        text: paint.count ?? String.fromCharCode(icon.codePoint),
        style: TextStyle(
          color: paint.ink,
          fontSize: paint.count == null ? 23 : 15,
          fontWeight: paint.count == null ? null : FontWeight.w700,
          fontFamily: paint.count == null ? icon.fontFamily : null,
          package: paint.count == null ? icon.fontPackage : null,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, center - Offset(label.width / 2, label.height / 2));
    label.dispose();
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(size.toInt(), size.toInt());
    } finally {
      picture.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => YandexMap(onMapCreated: _onCreated);
}
