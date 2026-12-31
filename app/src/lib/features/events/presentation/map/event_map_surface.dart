import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../../domain/event_repository.dart';
import '../discovery_options.dart';

const defaultMapCenter = (latitude: 59.94, longitude: 30.31);
const maxEventMapZoom = 18.0;
const mapCameraAnimationMilliseconds = 450;

class MapCameraTarget {
  const MapCameraTarget(this.center, this.zoom, {this.bounds, this.animated});

  final GeoPoint center;
  final double zoom;
  final EventMapBounds? bounds;
  final bool? animated;
}

typedef MapMarkerStyle = ({
  String? imageUrl,
  String? borderColor,
  String shape,
  bool isFavorite,
  bool isPast,
});

typedef MapMarkerPose = ({double latitude, double longitude, double opacity});
typedef ExitingMapMarker = ({EventMarker marker, MapMarkerStyle? style});
typedef MarkerPath = ({MapMarkerPose from, MapMarkerPose to});

/// Frames of one transition share the same paths. Only progress changes.
class MapMarkerMotionFrame {
  const MapMarkerMotionFrame({
    this.paths = const {},
    this.exiting = const {},
    this.progress = 0,
  });

  final Map<String, MarkerPath> paths;
  final Map<String, ExitingMapMarker> exiting;
  final double progress;

  MapMarkerPose? poseFor(String id) {
    final path = paths[id];
    if (path == null) return null;
    final (:from, :to) = path;
    return (
      latitude: from.latitude + (to.latitude - from.latitude) * progress,
      longitude: normalizeLongitude(
        from.longitude +
            normalizeLongitude(to.longitude - from.longitude) * progress,
      ),
      opacity: from.opacity + (to.opacity - from.opacity) * progress,
    );
  }
}

MapMarkerPose markerPose(EventMarker marker) =>
    (latitude: marker.latitude, longitude: marker.longitude, opacity: 1);

typedef MapOffsetFromCenter = Offset? Function(GeoPoint position);

typedef MapSurfaceState = ({
  MapCameraTarget initialCamera,
  ValueListenable<MapCameraTarget?> cameraTarget,
  List<EventMarker> markers,
  Map<String, MapMarkerStyle> markerStyles,
  ValueListenable<MapMarkerMotionFrame> markerMotion,
  void Function(MapViewport, MapOffsetFromCenter) onCameraFrame,
  String? selectedMarkerId,
  ValueChanged<MapViewport> onViewport,
  ValueChanged<EventMarker> onMarkerTap,
  ValueChanged<EventMarker> onMarkerHold,
  ValueChanged<GeoPoint> onMapHold,
  bool holdingPreview,
  VoidCallback onMapTap,
});

EventMarker? nearestHoldMarker(
  MapSurfaceState surface,
  Offset position,
  double radius,
  Offset? Function(EventMarker) project,
) {
  EventMarker? nearest;
  var maxDistance = radius * radius;
  for (final marker in surface.markers) {
    if (marker.eventId == null &&
        !surface.markerStyles.containsKey(marker.id)) {
      continue;
    }
    final center = project(marker);
    if (center == null) continue;
    final distance = (center - position).distanceSquared;
    if (distance <= maxDistance) {
      nearest = marker;
      maxDistance = distance;
    }
  }
  return nearest;
}

/// Claims the pointer only after a hold so the map cannot also pan it.
class MapHoldDetector extends StatelessWidget {
  const MapHoldDetector({
    super.key,
    required this.hitTest,
    required this.pointAt,
    required this.onMarkerHold,
    required this.onMapHold,
    required this.child,
  });

  final EventMarker? Function(Offset position) hitTest;
  final GeoPoint? Function(Offset position) pointAt;
  final ValueChanged<EventMarker> onMarkerHold;
  final ValueChanged<GeoPoint> onMapHold;
  final Widget child;

  void _start(LongPressStartDetails details) {
    // Ordinary taps and pans must never project the entire marker layer.
    final position = details.localPosition;
    final marker = hitTest(position);
    if (marker != null) {
      onMarkerHold(marker);
    } else {
      final point = pointAt(position);
      if (point != null) onMapHold(point);
    }
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    gestures: {
      LongPressGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(
              duration: const Duration(milliseconds: 420),
            ),
            (recognizer) => recognizer.onLongPressStart = _start,
          ),
    },
    child: child,
  );
}

double normalizeLongitude(double longitude) =>
    longitude >= -180 && longitude <= 180
    ? longitude
    : (longitude + 180) % 360 - 180;
