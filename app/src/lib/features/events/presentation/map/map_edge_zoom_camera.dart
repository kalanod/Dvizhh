import 'dart:math' as math;

import 'package:flutter/animation.dart';

import '../discovery_options.dart';
import 'event_map_surface.dart';

/// The target stays fixed until the finger is released, even if the visible
/// markers regroup mid-gesture.
class MapEdgeZoomCamera {
  MapEdgeZoomCamera(this.start, {required this.anchor}) : _target = start;

  static const _captureRadius = 56.0;
  static const _dragPixelsPerZoomLevel = 90.0;
  // Centering still completes over 90 logical pixels of vertical drag.
  static const _focusZoomDistance = 1.0;
  final MapCameraTarget start;
  final GeoPoint? anchor;
  MapCameraTarget _target;
  MapCameraTarget get target => _target;
  double _focus = 0;

  static GeoPoint? nearestAnchor(
    Iterable<GeoPoint> candidates,
    MapOffsetFromCenter? offsetFromCenter,
  ) {
    if (offsetFromCenter == null) return null;
    GeoPoint? nearest;
    var limit = _captureRadius * _captureRadius;
    for (final candidate in candidates) {
      final distance = offsetFromCenter(candidate)?.distanceSquared;
      if (distance == null || !distance.isFinite || distance > limit) continue;
      if (nearest != null && distance == limit) continue;
      nearest = candidate;
      limit = distance;
    }
    return nearest;
  }

  MapCameraTarget? move(double drag) {
    final zoom = (start.zoom + drag / _dragPixelsPerZoomLevel).clamp(
      3.0,
      maxEventMapZoom,
    );
    final zoomChange = zoom - target.zoom;
    if (zoomChange == 0) return null;
    final point = anchor;
    if (point == null || zoomChange < 0) {
      return _target = MapCameraTarget(target.center, zoom, animated: false);
    }

    _focus = math.min(1, _focus + zoomChange / _focusZoomDistance);
    final progress = Curves.easeOutCubic.transform(_focus);
    final from = start.center;
    final center = _focus == 1
        ? point
        : (
            latitude:
                from.latitude + (point.latitude - from.latitude) * progress,
            longitude: normalizeLongitude(
              from.longitude +
                  normalizeLongitude(point.longitude - from.longitude) *
                      progress,
            ),
          );
    return _target = MapCameraTarget(center, zoom, animated: false);
  }
}
