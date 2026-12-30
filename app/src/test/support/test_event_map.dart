import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'package:dvizzh_app/core/platform/device_location.dart';
import 'package:dvizzh_app/features/events/domain/event_repository.dart';
import 'package:dvizzh_app/features/events/presentation/discovery_options.dart';
import 'package:dvizzh_app/features/events/presentation/map/event_map_surface.dart';
import 'package:dvizzh_app/features/events/presentation/map/map_cover_media.dart';
import 'package:dvizzh_app/features/events/presentation/map/map_marker_icon.dart';
import 'package:dvizzh_app/features/events/presentation/map/map_user_dot.dart';

// Test renderer with camera gestures and event overlays, without a basemap.
class TestEventMap extends ConsumerStatefulWidget {
  const TestEventMap({
    super.key,
    required this.surface,
    required this.userLocation,
  });

  final MapSurfaceState surface;
  final ValueListenable<DeviceCoordinates?> userLocation;

  @override
  ConsumerState<TestEventMap> createState() => _TestEventMapState();
}

class _TestEventMapState extends ConsumerState<TestEventMap>
    with SingleTickerProviderStateMixin {
  final _map = MapController();
  late final _cameraAnimation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: mapCameraAnimationMilliseconds),
  );
  ({LatLng center, double zoom, MapCameraTarget target})? _transition;
  Timer? _settle;
  bool _ready = false;
  bool _cameraScheduled = false;
  bool _publishSettled = false;

  @override
  void initState() {
    super.initState();
    _cameraAnimation
      ..addListener(_animateCamera)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _transition = null;
          _scheduleViewport(settled: true);
        }
      });
    widget.surface.cameraTarget.addListener(_move);
  }

  @override
  void dispose() {
    widget.surface.cameraTarget.removeListener(_move);
    _settle?.cancel();
    _cameraAnimation.dispose();
    _map.dispose();
    super.dispose();
  }

  void _scheduleViewport({bool settled = false}) {
    _publishSettled = settled;
    if (_cameraScheduled) return;
    _cameraScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _cameraScheduled = false;
      if (!mounted || !_ready) return;
      final camera = _map.camera;
      final bounds = camera.visibleBounds;
      final viewport = (
        west: normalizeLongitude(bounds.west),
        east: normalizeLongitude(bounds.east),
        south: bounds.south.clamp(-90.0, 90.0),
        north: bounds.north.clamp(-90.0, 90.0),
        latitude: camera.center.latitude,
        longitude: normalizeLongitude(camera.center.longitude),
        zoom: camera.zoom,
      );
      widget.surface.onCameraFrame(viewport, _offsetFromCenter);
      if (_publishSettled) widget.surface.onViewport(viewport);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _move() {
    final target = widget.surface.cameraTarget.value;
    if (!_ready || target == null) return;
    _cameraAnimation.stop();
    _transition = null;
    _settle?.cancel();
    final bounds = target.bounds;
    if (bounds != null &&
        bounds.west < bounds.east &&
        bounds.south < bounds.north) {
      final fit = CameraFit.bounds(
        bounds: LatLngBounds(
          LatLng(bounds.south, bounds.west),
          LatLng(bounds.north, bounds.east),
        ),
        padding: const EdgeInsets.all(64),
        maxZoom: maxEventMapZoom,
        minZoom: target.zoom,
      );
      _map.fitCamera(fit);
    } else if (target.animated == true) {
      final current = _map.camera;
      _transition = (
        center: current.center,
        zoom: current.zoom,
        target: target,
      );
      _cameraAnimation.forward(from: 0);
      return;
    } else {
      _map.move(
        LatLng(target.center.latitude, target.center.longitude),
        target.zoom,
      );
    }
    _settle?.cancel();
    _scheduleViewport(settled: true);
  }

  void _animateCamera() {
    final transition = _transition;
    if (transition == null) return;
    final target = transition.target;
    final start = transition.center;
    final center = target.center;
    final progress = Curves.easeOutCubic.transform(_cameraAnimation.value);
    final zoomProgress = const Cubic(
      .18,
      .72,
      .34,
      1.08,
    ).transform(_cameraAnimation.value);
    final delta = normalizeLongitude(center.longitude - start.longitude);
    _map.move(
      LatLng(
        start.latitude + (center.latitude - start.latitude) * progress,
        normalizeLongitude(start.longitude + delta * progress),
      ),
      (transition.zoom + (target.zoom - transition.zoom) * zoomProgress).clamp(
        3.0,
        maxEventMapZoom,
      ),
    );
  }

  EventMarker? _hitTestMarker(Offset position) {
    if (!_ready) return null;
    final camera = _map.camera;
    return nearestHoldMarker(widget.surface, position, mapMarkerSize / 2, (
      marker,
    ) {
      final pose =
          widget.surface.markerMotion.value.poseFor(marker.id) ??
          markerPose(marker);
      return _projectNear(camera, (
        latitude: pose.latitude,
        longitude: pose.longitude,
      ), position);
    });
  }

  GeoPoint? _pointAt(Offset position) {
    if (!_ready) return null;
    final point = _map.camera.screenOffsetToLatLng(position);
    return (
      latitude: point.latitude,
      longitude: normalizeLongitude(point.longitude),
    );
  }

  Offset? _offsetFromCenter(GeoPoint point) {
    if (!mounted || !_ready) return null;
    final camera = _map.camera;
    final center = camera.nonRotatedSize.center(Offset.zero);
    return _projectNear(camera, point, center) - center;
  }

  Offset _projectNear(MapCamera camera, GeoPoint point, Offset reference) {
    final position = camera.latLngToScreenOffset(
      LatLng(point.latitude, point.longitude),
    );
    final worldWidth = camera.getWorldWidthAtZoom();
    if (worldWidth == 0) return position;
    final shift =
        ((reference.dx - position.dx) / worldWidth).round() * worldWidth;
    return position.translate(shift, 0);
  }

  @override
  Widget build(BuildContext context) {
    final surface = widget.surface;
    final scheme = Theme.of(context).colorScheme;
    final initial = surface.initialCamera;
    return MapHoldDetector(
      hitTest: _hitTestMarker,
      pointAt: _pointAt,
      onMapHold: widget.surface.onMapHold,
      onMarkerHold: surface.onMarkerHold,
      child: FlutterMap(
        mapController: _map,
        options: MapOptions(
          backgroundColor: scheme.surfaceContainer,
          initialCenter: LatLng(
            initial.center.latitude,
            initial.center.longitude,
          ),
          initialZoom: initial.zoom,
          minZoom: 3,
          maxZoom: maxEventMapZoom,
          interactionOptions: InteractionOptions(
            flags: surface.holdingPreview
                ? InteractiveFlag.doubleTapZoom
                : InteractiveFlag.all & ~InteractiveFlag.rotate,
            flingAnimationMinVelocity: 400,
          ),
          onTap: (_, _) {
            if (!surface.holdingPreview) surface.onMapTap();
          },
          onMapReady: () {
            _ready = true;
            if (surface.cameraTarget.value == null) {
              _scheduleViewport(settled: true);
            } else {
              _move();
            }
          },
          onPositionChanged: (_, hasGesture) {
            _settle?.cancel();
            _scheduleViewport();
            if (_transition != null) {
              if (!hasGesture) return;
              _cameraAnimation.stop();
              _transition = null;
            }
            _settle = Timer(
              const Duration(milliseconds: 350),
              () => _scheduleViewport(settled: true),
            );
          },
        ),
        children: [
          _eventMarkerLayer(surface, scheme),
          ValueListenableBuilder<DeviceCoordinates?>(
            valueListenable: widget.userLocation,
            builder: (context, position, child) {
              if (position == null) return const SizedBox.shrink();
              return IgnorePointer(
                child: MarkerLayer(
                  markers: [
                    Marker(
                      point: LatLng(position.latitude, position.longitude),
                      width: mapUserDotSize,
                      height: mapUserDotSize,
                      child: child!,
                    ),
                  ],
                ),
              );
            },
            child: const MapUserDot(),
          ),
        ],
      ),
    );
  }

  Widget _eventMarkerLayer(MapSurfaceState surface, ColorScheme scheme) {
    final active = {
      for (final marker in surface.markers)
        marker.id: _marker(marker, scheme, surface.markerStyles[marker.id]),
    };
    Map<String, ExitingMapMarker>? lastExits;
    Map<String, Marker> exits = const {};
    return ValueListenableBuilder<MapMarkerMotionFrame>(
      valueListenable: surface.markerMotion,
      builder: (context, motion, _) {
        if (!identical(lastExits, motion.exiting)) {
          lastExits = motion.exiting;
          exits = {
            for (final entry in motion.exiting.entries)
              if (!active.containsKey(entry.key))
                entry.key: _marker(
                  entry.value.marker,
                  scheme,
                  entry.value.style,
                  interactive: false,
                ),
          };
        }
        return MarkerLayer(
          markers: [
            for (final entry in exits.entries)
              _placeMarker(entry.value, motion.poseFor(entry.key)),
            for (final entry in active.entries)
              _placeMarker(entry.value, motion.poseFor(entry.key)),
          ],
        );
      },
    );
  }

  Marker _placeMarker(Marker marker, MapMarkerPose? pose) {
    if (pose == null) return marker;
    return Marker(
      key: marker.key,
      point: LatLng(pose.latitude, pose.longitude),
      width: marker.width,
      height: marker.height,
      child: pose.opacity == 1
          ? marker.child
          : Opacity(opacity: pose.opacity, child: marker.child),
    );
  }

  Marker _marker(
    EventMarker marker,
    ColorScheme scheme,
    MapMarkerStyle? style, {
    bool interactive = true,
  }) {
    final surface = widget.surface;
    final url = style?.imageUrl;
    final artwork = Consumer(
      builder: (context, ref, _) => MapMarkerIcon(
        appearance: markerAppearance(
          scheme,
          marker,
          style,
          selected: interactive && marker.id == surface.selectedMarkerId,
        ),
        bytes: url == null
            ? null
            : ref.watch(mapCoverMediaProvider(url)).asData?.value,
      ),
    );
    final child = interactive
        ? Tooltip(
            triggerMode: TooltipTriggerMode.manual,
            message: marker.title ?? '${marker.count} событий',
            child: Semantics(
              button: true,
              selected: marker.id == surface.selectedMarkerId,
              child: Material(
                type: MaterialType.transparency,
                child: InkResponse(
                  highlightColor: Colors.transparent,
                  splashFactory: NoSplash.splashFactory,
                  onTap: () {
                    if (!widget.surface.holdingPreview) {
                      widget.surface.onMarkerTap(marker);
                    }
                  },
                  child: artwork,
                ),
              ),
            ),
          )
        : IgnorePointer(child: ExcludeSemantics(child: artwork));
    return Marker(
      key: ValueKey(marker.id),
      point: LatLng(marker.latitude, marker.longitude),
      width: mapMarkerSize,
      height: mapMarkerSize,
      child: child,
    );
  }
}
