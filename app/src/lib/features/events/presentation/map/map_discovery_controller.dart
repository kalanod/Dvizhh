import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../../data/map_point_cache.dart';
import '../../domain/event.dart';
import '../../domain/map_cell_tree.dart';
import '../../domain/event_repository.dart';
import '../../domain/map_clustering.dart';
import '../../domain/map_discovery_projection.dart';
import '../../domain/map_points.dart';
import 'event_map_surface.dart';

typedef MapDiscoverySnapshot = ({
  List<Event> rows,
  List<EventMarker> markers,
  Map<String, List<EventMapPoint>> members,
  Map<String, MapMarkerStyle> styles,
  bool covered,
  int? clusterLevel,
});

class MapDiscoveryController {
  final _ordered = Expando<LinkedHashMap<MapPointQuery, MapOrderedCell>>();
  _MapLayer? _cachedLayer;
  int? _clusterLevel;
  MapCellWindow? _window;
  MapViewport? _viewport;
  (MapPointCache, int, MapPointQuery, MapCellWindow)? _source;
  List<MapCellContents> _contents = const [];
  bool _covered = false;
  (MapViewport, Set<String>?, _MapLayer, bool)? _inputs;
  late MapDiscoverySnapshot _result;

  MapCellWindow windowFor(MapViewport viewport) {
    if (_viewport != viewport) {
      _window = MapCellWindow(viewport, previous: _window);
      _viewport = viewport;
    }
    return _window!;
  }

  MapDiscoverySnapshot snapshot({
    required MapViewport? viewport,
    required MapPointQuery query,
    required MapPointCache cache,
    Set<String>? selectedEventIds,
  }) {
    if (viewport == null) {
      return (
        rows: const [],
        markers: const [],
        members: const {},
        styles: const {},
        covered: false,
        clusterLevel: null,
      );
    }
    final window = windowFor(viewport);
    final nominalLevel = mapClusterLevel(viewport.zoom);
    final previous = _clusterLevel;
    final level = _clusterLevel =
        previous != null &&
            viewport.zoom >= previous - 2.10 &&
            viewport.zoom < previous - .90
        ? previous
        : nominalLevel;
    final requested = query.dataQuery;
    final source = (cache, cache.revision, requested, window);
    if (_source != source) {
      final contents = [
        for (final cell in window.buffered)
          if (cache.cellContents(requested, cell) case final content
              when content.points.isNotEmpty)
            content,
      ];
      if (!listEquals(_contents, contents)) _contents = contents;
      _covered = cache.hasCoverage(requested, window.visible);
      _source = source;
    }
    final contents = _contents;
    var layer = _cachedLayer;
    if (layer == null ||
        layer.query != query ||
        layer.level != level ||
        !identical(layer.contents, contents)) {
      layer = _cachedLayer = _buildLayer(cache, query, level, contents, layer);
    }
    final inputs = (viewport, selectedEventIds, layer, _covered);
    if (_inputs == inputs) return _result;
    _inputs = inputs;
    return _result = (
      rows: layer.rows(viewport, window.visible, selectedEventIds),
      markers: layer.markers,
      members: layer.members,
      styles: layer.styles,
      covered: _covered,
      clusterLevel: level,
    );
  }

  _MapLayer _buildLayer(
    MapPointCache cache,
    MapPointQuery query,
    int level,
    List<MapCellContents> contents,
    _MapLayer? previous,
  ) {
    // At a cell boundary a moved event can be present in two responses until
    // both cells are revalidated. Only the newest observed record can own it.
    final owners = <String, (MapCellContents, EventMapPoint)>{};
    final duplicates = <MapCellContents>{};
    final requested = query.dataQuery;
    for (final content in contents) {
      for (final point in content.points) {
        final id = point.event.id;
        final owner = owners[id];
        if (owner == null ||
            cache.observedOrder(requested, point) >
                cache.observedOrder(requested, owner.$2)) {
          if (owner != null) duplicates.add(owner.$1);
          owners[id] = (content, point);
        } else {
          duplicates.add(content);
        }
      }
    }
    final projections = [
      for (final content in contents)
        (duplicates.contains(content)
                ? MapOrderedCell(
                    content.cell,
                    _ranked(content, query).points
                        .where(
                          (point) =>
                              identical(owners[point.event.id]?.$1, content),
                        )
                        .toList(),
                  )
                : _ranked(content, query))
            .projection(level),
    ];
    return _MapLayer(query, level, contents, projections, previous);
  }

  MapOrderedCell _ranked(MapCellContents content, MapPointQuery query) {
    final variants = _ordered[content] ??= LinkedHashMap();
    final known = variants.remove(query);
    final ranked = known ?? _buildOrdering(content, query);
    variants[query] = ranked;
    if (variants.length > 4) variants.remove(variants.keys.first);
    return ranked;
  }

  MapOrderedCell _buildOrdering(MapCellContents content, MapPointQuery query) {
    final parent = content.parent;
    if (parent != null) return _ranked(parent, query).child(content.cell);
    final fragments = content.fragments;
    if (fragments.isEmpty) {
      final points = content.points.where(query.includes).toList()
        ..sort(query.compare);
      return MapOrderedCell(content.cell, points);
    }
    final accepted = content.points.toSet();
    final points = mergeRankedCells(
      fragments.map((fragment) => _ranked(fragment, query).points),
      query.compare,
    ).where(accepted.remove).toList(growable: false);
    return MapOrderedCell(content.cell, points);
  }
}

class _MapLayer {
  _MapLayer(
    this.query,
    this.level,
    this.contents,
    this.projections,
    _MapLayer? previous,
  ) {
    _rows = previous?._rows ?? const [];
    final groups = [for (final projection in projections) ...projection.groups];
    final nextMarkers = [for (final group in groups) group.marker];
    markers = listEquals(previous?.markers, nextMarkers)
        ? previous!.markers
        : List.unmodifiable(nextMarkers);
    final nextMembers = {
      for (final group in groups) group.marker.id: group.points,
    };
    members = mapEquals(previous?.members, nextMembers)
        ? previous!.members
        : Map.unmodifiable(nextMembers);
    final nextStyles = {
      for (final group in groups)
        group.marker.id: (
          imageUrl: group.points.first.event.coverUrl,
          borderColor: group.points.first.borderColor,
          shape: group.points.first.shape,
          isFavorite: group.points.first.event.isFavorite,
          isPast: group.points.first.isPast,
        ),
    };
    styles = mapEquals(previous?.styles, nextStyles)
        ? previous!.styles
        : Map.unmodifiable(nextStyles);
  }

  final MapPointQuery query;
  final int level;
  final List<MapCellContents> contents;
  final List<MapDiscoveryProjection> projections;
  late final List<EventMarker> markers;
  late final Map<String, List<EventMapPoint>> members;
  late final Map<String, MapMarkerStyle> styles;
  List<List<EventMapPoint>>? _parts;
  List<Event> _rows = const [];

  List<Event> rows(
    MapViewport viewport,
    Set<MapCell> visible,
    Set<String>? selection,
  ) {
    // Buffered markers stay on the map. Only a selected group can include
    // events outside the viewport in the list.
    final parts = [
      for (final (index, projection) in projections.indexed)
        if (selection != null || visible.contains(contents[index].cell))
          projection.rows(viewport, selection),
    ];
    if (listEquals(_parts, parts)) return _rows;
    _parts = parts;
    final result = mergeRankedCells(
      parts,
      query.compare,
    ).map((point) => point.event).toList(growable: false);
    if (!listEquals(_rows, result)) _rows = List.unmodifiable(result);
    return _rows;
  }
}
