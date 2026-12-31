import 'dart:math' as math;

import 'event.dart';
import 'event_repository.dart';

typedef EventMapPoint = ({
  Event event,
  bool isPast,
  double latitude,
  double longitude,
  String? borderColor,
  String shape,
  List<Object?> rank,
});

typedef EventMapPointPage = ({
  List<EventMapPoint> items,
  String? revision,
  bool unchanged,
  String? nextCursor,
});
typedef MapPointOrigin = ({double latitude, double longitude});
typedef MapPointQuery = ({EventQuery filters, MapPointOrigin? origin});

extension MapPointQueryProjection on MapPointQuery {
  bool needsCell(MapCell cell) {
    final point = filters.scope.target;
    return point == null ||
        mapCellAt(cell.zoom, point.latitude, point.longitude) == cell;
  }

  MapPointQuery get dataQuery => (
    filters: (
      scope: filters.scope,
      text: filters.text.trim(),
      tagId: null,
      dateFrom: filters.dateFrom,
      dateTo: filters.dateTo,
      availableOnly: filters.availableOnly,
      sort: switch (filters.sort) {
        'start' || 'title' => 'novelty',
        final sort => sort,
      },
    ),
    origin: origin,
  );

  bool includes(EventMapPoint point) {
    final event = point.event;
    return filters.tagId == null ||
        event.tags.any((tag) => tag.id == filters.tagId);
  }

  int compare(EventMapPoint a, EventMapPoint b) {
    if (filters.sort != 'start' && filters.sort != 'title') {
      return compareMapPoints(a, b);
    }
    // The leading key is the server's audience priority, shared by every sort.
    final audience = (a.rank.firstOrNull as num? ?? 0).compareTo(
      b.rank.firstOrNull as num? ?? 0,
    );
    if (audience != 0) return audience;
    if (filters.sort == 'title') {
      final folded = _compareText(
        a.event.title.toLowerCase(),
        b.event.title.toLowerCase(),
      );
      if (folded != 0) return folded;
      final title = _compareText(a.event.title, b.event.title);
      if (title != 0) return title;
    }
    final start = a.event.startsAt.compareTo(b.event.startsAt);
    return start != 0 ? start : a.event.id.compareTo(b.event.id);
  }
}

int _compareText(String a, String b) {
  final left = a.runes.iterator;
  final right = b.runes.iterator;
  while (left.moveNext()) {
    if (!right.moveNext()) return 1;
    final order = left.current.compareTo(right.current);
    if (order != 0) return order;
  }
  return right.moveNext() ? -1 : 0;
}

abstract interface class MapPointRepository {
  Future<EventMapPointPage> points(
    MapPointQuery query,
    MapViewport area, {
    String? revision,
    String? cursor,
  });
}

typedef MapCell = ({int zoom, int x, int y});

MapCell mapCellAncestor(MapCell cell, int zoom) {
  final shift = cell.zoom - zoom;
  return (zoom: zoom, x: cell.x >> shift, y: cell.y >> shift);
}

bool mapCellContains(MapCell parent, MapCell cell) =>
    parent.zoom <= cell.zoom && mapCellAncestor(cell, parent.zoom) == parent;

Iterable<MapCell> mapCellChildren(MapCell cell) sync* {
  final x = cell.x * 2;
  final y = cell.y * 2;
  for (var row = 0; row < 2; row++) {
    for (var column = 0; column < 2; column++) {
      yield (zoom: cell.zoom + 1, x: x + column, y: y + row);
    }
  }
}

Map<MapCell, List<EventMapPoint>> splitMapCell(
  MapCell parent,
  Iterable<EventMapPoint> points,
) {
  final result = <MapCell, List<EventMapPoint>>{};
  for (final point in points) {
    final child = mapCellAt(parent.zoom + 1, point.latitude, point.longitude);
    (result[child] ??= []).add(point);
  }
  return result;
}

double _longitude(double x) => x * 360 - 180;
double _latitude(double y) =>
    (2 * math.atan(math.exp(math.pi * (1 - 2 * y))) - math.pi / 2) *
    180 /
    math.pi;

double _projectY(double latitude) {
  final sine = math.sin(
    latitude.clamp(-85.05112878, 85.05112878) * math.pi / 180,
  );
  return (.5 - math.log((1 + sine) / (1 - sine)) / (4 * math.pi)).clamp(0, 1);
}

int _column(double longitude, int size) =>
    ((longitude + 180) / 360 * size).floor().clamp(0, size - 1);

int _row(double latitude, int size) =>
    (_projectY(latitude) * size).floor().clamp(0, size - 1);

MapCell mapCellAt(int zoom, double latitude, double longitude) {
  final size = 1 << zoom;
  return (zoom: zoom, x: _column(longitude, size), y: _row(latitude, size));
}

MapViewport mapCellViewport(MapCell cell) {
  final size = 1 << cell.zoom;
  return (
    west: _longitude(cell.x / size),
    east: _longitude((cell.x + 1) / size),
    north: cell.y == 0 ? 90 : _latitude(cell.y / size),
    south: cell.y == size - 1 ? -90 : _latitude((cell.y + 1) / size),
    latitude: _latitude((cell.y + .5) / size),
    longitude: _longitude((cell.x + .5) / size),
    zoom: cell.zoom.toDouble(),
  );
}

typedef _CellRange = ({int zoom, int left, int right, int top, int bottom});

/// Shared by local discovery and loading. Only crossing a tile boundary
/// changes the sets, even though the exact visible events can change sooner.
class MapCellWindow {
  MapCellWindow._(this._range);

  final _CellRange _range;
  late final visible = _cells(0);
  late final buffered = _cells(1);
  late final surrounding = Set<MapCell>.unmodifiable(
    buffered.difference(visible),
  );

  factory MapCellWindow(MapViewport viewport, {MapCellWindow? previous}) {
    final zoom = (viewport.zoom.floor() - 2).clamp(0, 16);
    final size = 1 << zoom;
    final range = (
      zoom: zoom,
      left: _column(viewport.west, size),
      right:
          _column(viewport.east, size) +
          (viewport.east < viewport.west ? size : 0),
      top: _row(viewport.north, size),
      bottom: _row(viewport.south, size),
    );
    return previous != null && previous._range == range
        ? previous
        : MapCellWindow._(range);
  }

  Set<MapCell> _cells(int padding) {
    final (:zoom, :left, :right, :top, :bottom) = _range;
    final size = 1 << zoom;
    final lastRow = math.min(size - 1, bottom + padding);
    return Set.unmodifiable({
      for (var y = math.max(0, top - padding); y <= lastRow; y++)
        for (var x = left - padding; x <= right + padding; x++)
          (zoom: zoom, x: x % size, y: y),
    });
  }
}

bool mapContainsPoint(MapViewport area, double latitude, double longitude) =>
    latitude >= area.south &&
    latitude <= area.north &&
    (area.west <= area.east
        ? longitude >= area.west && longitude <= area.east
        : longitude >= area.west || longitude <= area.east);

int compareMapPoints(EventMapPoint a, EventMapPoint b) {
  for (var i = 0; i < math.min(a.rank.length, b.rank.length); i++) {
    final left = a.rank[i];
    final right = b.rank[i];
    if (left == right) continue;
    if (left == null) return 1;
    if (right == null) return -1;
    final order = left is num && right is num
        ? left.compareTo(right)
        : left.toString().compareTo(right.toString());
    if (order != 0) return order;
  }
  return a.event.id.compareTo(b.event.id);
}
