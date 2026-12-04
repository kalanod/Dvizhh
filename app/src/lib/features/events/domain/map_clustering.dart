import 'event_repository.dart';
import 'map_points.dart';

typedef LocalMapMarker = ({EventMarker marker, List<EventMapPoint> points});

int mapClusterLevel(double zoom) => (zoom.floor() + 2).clamp(0, 24);

LocalMapMarker markerForMapCell(MapCell cell, List<EventMapPoint> points) {
  final first = points.first;
  final count = points.length;
  // Fixed precision keeps the anchor independent of the selected ordering.
  const precision = 100000000;
  var latitude = 0;
  var longitude = 0;
  for (final point in points) {
    latitude += (point.latitude * precision).round();
    longitude += (point.longitude * precision).round();
  }
  return (
    marker: (
      id: count == 1
          ? 'point:${first.event.id}'
          : 'group:${cell.zoom}:${cell.x}:${cell.y}',
      eventId: count == 1 ? first.event.id : null,
      title: count == 1 ? first.event.title : null,
      latitude: count == 1 ? first.latitude : latitude / count / precision,
      longitude: count == 1 ? first.longitude : longitude / count / precision,
      count: count,
      selectionToken: null,
      bounds: null,
    ),
    points: points,
  );
}
