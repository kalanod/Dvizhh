import 'package:flutter/foundation.dart';

import '../../domain/event_repository.dart';
import '../discovery_options.dart';

const defaultMapCenter = (latitude: 59.94, longitude: 30.31);
const maxEventMapZoom = 18.0;

class MapCameraTarget {
  const MapCameraTarget(this.center, this.zoom, {this.bounds});

  final GeoPoint center;
  final double zoom;
  final EventMapBounds? bounds;
}

typedef MapSurfaceState = ({
  MapCameraTarget initialCamera,
  ValueListenable<MapCameraTarget?> cameraTarget,
  List<EventMarker> markers,
  String? selectedMarkerId,
  ValueChanged<MapViewport> onViewport,
  ValueChanged<EventMarker> onMarkerTap,
  VoidCallback onMapTap,
});

String clusterCount(int count) => count > 99 ? '99+' : count.toString();

double normalizeLongitude(double longitude) =>
    longitude >= -180 && longitude <= 180
    ? longitude
    : (longitude + 180) % 360 - 180;
