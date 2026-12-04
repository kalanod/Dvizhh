import 'map_points.dart';

/// Snapshot of one cell. A slice of a loaded parent keeps its provenance so
/// derived orderings can be sliced in the same way.
class MapCellContents {
  MapCellContents._(
    this.cell,
    List<EventMapPoint> points,
    this.parent,
    this._completeRevision, {
    this.fragments = const [],
  }) : points = List.unmodifiable(points);

  final MapCell cell;
  final List<EventMapPoint> points;
  final MapCellContents? parent;
  final List<MapCellContents> fragments;
  final int _completeRevision;
  Map<MapCell, MapCellContents>? _children;

  MapCellContents child(MapCell cell) {
    final children = _children ??= {
      for (final entry in splitMapCell(this.cell, points).entries)
        entry.key: MapCellContents._(
          entry.key,
          entry.value,
          this,
          _completeRevision,
        ),
    };
    return children[cell] ??
        MapCellContents._(cell, const [], null, _completeRevision);
  }
}

class MapCellTree {
  static const _rootCell = (zoom: 0, x: 0, y: 0);
  static const _capacity = 256;
  final _root = _CellNode();
  final _observed = Expando<int>();
  int _revision = 0;

  int observedOrder(EventMapPoint point) => _observed[point.event] ?? 0;
  final _resolved = <MapCell, MapCellContents>{};

  bool get isEmpty => _root.source == null && _root.children.isEmpty;

  void write(
    MapCell cell,
    List<EventMapPoint>? points, {
    bool complete = false,
  }) {
    if (points != null) {
      _revision++;
      for (final point in points) {
        _observed[point.event] ??= _revision;
      }
    }
    _write(_root, _rootCell, cell, points, complete);
    _resolved.removeWhere(
      (key, _) => mapCellContains(key, cell) || mapCellContains(cell, key),
    );
  }

  void _write(
    _CellNode node,
    MapCell current,
    MapCell target,
    List<EventMapPoint>? points,
    bool complete,
  ) {
    if (current == target) {
      node.source = points == null
          ? null
          : MapCellContents._(current, points, null, complete ? _revision : 0);
      node.revision = _revision;
      node.complete = complete;
      return;
    }
    final key = mapCellAncestor(target, current.zoom + 1);
    final child = node.children.putIfAbsent(key, _CellNode.new);
    _write(child, key, target, points, complete);
    if (child.source == null && child.children.isEmpty) {
      node.children.remove(key);
    }
  }

  /// A complete ancestor covers every descendant. In the other direction
  /// all four quadrants must be covered, including quadrants with no events.
  List<MapCell>? coverage(MapCell cell, bool Function(MapCell) eligible) {
    var node = _root;
    for (var zoom = 0; zoom < cell.zoom; zoom++) {
      final current = mapCellAncestor(cell, zoom);
      if (node.complete && eligible(current)) return [current];
      final child = node.children[mapCellAncestor(cell, zoom + 1)];
      if (child == null) return null;
      node = child;
    }
    final result = <MapCell>[];
    return _collectCoverage(node, cell, eligible, result) ? result : null;
  }

  bool _collectCoverage(
    _CellNode node,
    MapCell cell,
    bool Function(MapCell) eligible,
    List<MapCell> result,
  ) {
    if (node.complete && eligible(cell)) {
      result.add(cell);
      return true;
    }
    if (node.children.length != 4) return false;
    return node.children.entries.every(
      (child) => _collectCoverage(child.value, child.key, eligible, result),
    );
  }

  List<MapCell> missingCoverage(MapCell cell, bool Function(MapCell) eligible) {
    var node = _root;
    for (var zoom = 0; zoom < cell.zoom; zoom++) {
      if (node.complete && eligible(mapCellAncestor(cell, zoom))) {
        return const [];
      }
      final child = node.children[mapCellAncestor(cell, zoom + 1)];
      if (child == null) return [cell];
      node = child;
    }
    return _missing(node, cell, eligible);
  }

  List<MapCell> _missing(
    _CellNode? node,
    MapCell cell,
    bool Function(MapCell) eligible,
  ) {
    if (node == null) return [cell];
    if (node.complete && eligible(cell)) return const [];
    if (node.children.isEmpty) return [cell];

    final missing = <MapCell>[];
    var partiallyCovered = false;
    for (final child in mapCellChildren(cell)) {
      final gaps = _missing(node.children[child], child, eligible);
      missing.addAll(gaps);
      if (gaps.length != 1 || gaps.single != child) partiallyCovered = true;
    }
    return partiallyCovered ? missing : [cell];
  }

  MapCellContents read(MapCell cell) {
    final known = _resolved.remove(cell);
    final value = known ?? _read(cell);
    _resolved[cell] = value;
    if (_resolved.length > _capacity) _resolved.remove(_resolved.keys.first);
    return value;
  }

  MapCellContents _read(MapCell cell) {
    _CellNode? node = _root;
    MapCellContents? base;
    for (var zoom = 0; zoom <= cell.zoom; zoom++) {
      final key = mapCellAncestor(cell, zoom);
      base = base?.child(key);
      if (zoom == cell.zoom) {
        return _resolve(node, key, base) ??
            MapCellContents._(key, const [], null, 0);
      }
      base = _applySource(node, key, base);
      node = node?.children[mapCellAncestor(cell, zoom + 1)];
      if (node == null && base == null) break;
    }
    return MapCellContents._(cell, const [], null, 0);
  }

  MapCellContents? _resolve(
    _CellNode? node,
    MapCell cell,
    MapCellContents? inherited,
  ) {
    final base = _applySource(node, cell, inherited);
    if (node == null || node.children.isEmpty) return base;
    final segments = <MapCellContents>[];
    var hasOverride = false;
    for (final child in mapCellChildren(cell)) {
      final inheritedChild = base?.child(child);
      final content = _resolve(node.children[child], child, inheritedChild);
      if (content != null) segments.add(content);
      hasOverride = hasOverride || !identical(content, inheritedChild);
    }
    if (!hasOverride) return base;
    final points = <String, EventMapPoint>{};
    for (final segment in segments) {
      for (final point in segment.points) {
        final existing = points[point.event.id];
        if (existing == null ||
            observedOrder(point) >= observedOrder(existing)) {
          points[point.event.id] = point;
        }
      }
    }
    return MapCellContents._(
      cell,
      points.values.toList(growable: false),
      null,
      0,
      fragments: List.unmodifiable(segments),
    );
  }

  MapCellContents? _applySource(
    _CellNode? node,
    MapCell cell,
    MapCellContents? base,
  ) {
    final source = node?.source;
    if (source == null || (base?._completeRevision ?? 0) > node!.revision) {
      return base;
    }
    if (base == null || node.complete) return source;
    final points = {
      for (final point in base.points) point.event.id: point,
      for (final point in source.points) point.event.id: point,
    };
    return MapCellContents._(
      cell,
      points.values.toList(growable: false),
      null,
      base._completeRevision,
      fragments: [base, source],
    );
  }
}

class _CellNode {
  final children = <MapCell, _CellNode>{};
  MapCellContents? source;
  bool complete = false;
  int revision = 0;
}
