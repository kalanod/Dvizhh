import 'dart:collection';
import 'dart:math' as math;

import 'event_repository.dart';
import 'map_clustering.dart';
import 'map_points.dart';

/// Merge independently ordered cell results without reordering their contents.
List<T> mergeRankedCells<T>(
  Iterable<Iterable<T>> parts,
  Comparator<T> compare,
) {
  final queue = SplayTreeSet<({int index, Iterator<T> items})>((a, b) {
    final order = compare(a.items.current, b.items.current);
    return order == 0 ? a.index.compareTo(b.index) : order;
  });
  for (final (index, part) in parts.indexed) {
    final iterator = part.iterator;
    if (iterator.moveNext()) queue.add((index: index, items: iterator));
  }
  final result = <T>[];
  while (queue.isNotEmpty) {
    final first = queue.first;
    queue.remove(first);
    result.add(first.items.current);
    if (first.items.moveNext()) queue.add(first);
  }
  return result;
}

class MapDiscoveryProjection {
  factory MapDiscoveryProjection(
    List<EventMapPoint> ranked,
    MapViewport area,
  ) => MapOrderedCell((
    zoom: 0,
    x: 0,
    y: 0,
  ), ranked).projection(mapClusterLevel(area.zoom));

  MapDiscoveryProjection._withGroups(List<LocalMapMarker> groups, this._visible)
    : groups = List.unmodifiable(groups);

  final List<LocalMapMarker> groups;
  final _VisibleMapEvents _visible;

  List<EventMapPoint> rows(MapViewport area, Set<String>? selection) =>
      _visible.rows(area, selection);
}

/// The order and viewport membership of events are independent of marker
/// clustering. All cluster levels of the same ranked cell share this index.
class _VisibleMapEvents {
  _VisibleMapEvents(this._ranked);

  final List<EventMapPoint> _ranked;
  late final _rankByEvent = {
    for (final (rank, point) in _ranked.indexed) point.event.id: rank,
  };
  late final _spatial = _MapPointSpatialIndex(_ranked);
  final _visibleRanks = SplayTreeSet<int>();
  MapViewport? _area;
  Set<String>? _selection;
  List<EventMapPoint> _rows = const [];

  List<EventMapPoint> rows(MapViewport area, Set<String>? selection) {
    final previous = _area;
    if (previous == area && identical(_selection, selection)) return _rows;
    var changed = false;
    if (previous == null ||
        _crossesDateline(previous) != _crossesDateline(area)) {
      _visibleRanks.clear();
      for (final point in _spatial._latitude.between(area.south, area.north)) {
        if (_contains(area, point)) {
          _visibleRanks.add(_rankByEvent[point.event.id]!);
        }
      }
      changed = true;
    } else {
      final candidates = {
        ..._spatial._latitude.shifted(previous.south, area.south),
        ..._spatial._latitude.shifted(previous.north, area.north),
        ..._spatial._longitude.shifted(previous.west, area.west),
        ..._spatial._longitude.shifted(previous.east, area.east),
      };
      for (final point in candidates) {
        final wasVisible = _contains(previous, point);
        final isVisible = _contains(area, point);
        if (wasVisible == isVisible) continue;
        final rank = _rankByEvent[point.event.id]!;
        if (isVisible) {
          _visibleRanks.add(rank);
        } else {
          _visibleRanks.remove(rank);
        }
        changed = true;
      }
    }
    final selectionChanged = !identical(selection, _selection);
    _area = area;
    _selection = selection;
    if (selection != null) {
      if (selectionChanged) {
        _rows = List.unmodifiable([
          for (final point in _ranked)
            if (selection.contains(point.event.id)) point,
        ]);
      }
    } else if (changed || selectionChanged) {
      _rows = List.unmodifiable([
        for (final rank in _visibleRanks) _ranked[rank],
      ]);
    }
    return _rows;
  }

  static bool _crossesDateline(MapViewport area) => area.west > area.east;

  static bool _contains(MapViewport area, EventMapPoint point) =>
      mapContainsPoint(area, point.latitude, point.longitude);
}

class MapOrderedCell {
  MapOrderedCell(this.cell, this.points);

  final MapCell cell;
  final List<EventMapPoint> points;
  Map<MapCell, MapOrderedCell>? _children;
  final _projections = <int, MapDiscoveryProjection>{};
  LocalMapMarker? _marker;
  late final _visible = _VisibleMapEvents(points);

  Map<MapCell, MapOrderedCell> get _childNodes => _children ??= {
    for (final entry in splitMapCell(cell, points).entries)
      entry.key: MapOrderedCell(entry.key, entry.value),
  };

  MapOrderedCell child(MapCell target) =>
      _childNodes[target] ?? MapOrderedCell(target, const []);

  Iterable<LocalMapMarker> _clusters(int level) sync* {
    if (points.isEmpty) return;
    if (level == cell.zoom) {
      yield _marker ??= markerForMapCell(cell, points);
    } else {
      for (final child in _childNodes.values) {
        yield* child._clusters(level);
      }
    }
  }

  MapDiscoveryProjection projection(int level) =>
      _projections.putIfAbsent(level, () {
        final byRepresentative = {
          for (final group in _clusters(level))
            group.points.first.event.id: group,
        };
        return MapDiscoveryProjection._withGroups([
          for (final point in points) ?byRepresentative[point.event.id],
        ], _visible);
      });
}

class _MapPointSpatialIndex {
  _MapPointSpatialIndex(List<EventMapPoint> points)
    : _latitude = _CoordinateIndex(points, (point) => point.latitude),
      _longitude = _CoordinateIndex(points, (point) => point.longitude);

  final _CoordinateIndex _latitude;
  final _CoordinateIndex _longitude;
}

class _CoordinateIndex {
  _CoordinateIndex(List<EventMapPoint> points, this.coordinate)
    : _points = [...points]
        ..sort((a, b) => coordinate(a).compareTo(coordinate(b)));

  final double Function(EventMapPoint) coordinate;
  final List<EventMapPoint> _points;

  Iterable<EventMapPoint> shifted(double previous, double next) =>
      previous == next
      ? const []
      : between(math.min(previous, next), math.max(previous, next));

  Iterable<EventMapPoint> between(double start, double end) sync* {
    var low = 0;
    var high = _points.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (coordinate(_points[mid]) < start) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    for (var index = low; index < _points.length; index++) {
      final point = _points[index];
      if (coordinate(point) > end) break;
      yield point;
    }
  }
}
