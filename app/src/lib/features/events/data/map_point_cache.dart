import 'dart:async';

import '../domain/map_cell_tree.dart';
import '../domain/map_points.dart';

typedef _CellPage = ({String? revision, List<EventMapPoint> items});
typedef _CellEntry = ({List<_CellPage> pages, DateTime checkedAt});

class MapPointCache {
  MapPointCache(this._repository, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final MapPointRepository _repository;
  final DateTime Function() _now;
  final _entries = <(MapPointQuery, MapCell), _CellEntry>{};
  final _partial = <(MapPointQuery, MapCell)>{};
  final _trees = <MapPointQuery, MapCellTree>{};
  final _emptyTree = MapCellTree();
  final _pending = <(int, MapPointQuery, MapCell), Future<void>>{};
  final _updates = StreamController<void>.broadcast();

  static const _freshFor = Duration(seconds: 45);
  static const _capacity = 96;
  static const _parallelism = 4;
  bool _disposed = false;
  int _generation = 0;

  int _revision = 0;
  int get revision => _revision;

  Stream<void> get updates => _updates.stream;

  void expire() {
    _generation++;
    if (_partial.isNotEmpty) {
      for (final (query, cell) in _partial) {
        _trees[query]?.write(cell, null);
      }
      _partial.clear();
      _notifyChange();
    }
    final expired = DateTime.fromMillisecondsSinceEpoch(0);
    _entries.updateAll(
      (key, entry) => (pages: entry.pages, checkedAt: expired),
    );
  }

  void removeEvent(String eventId) {
    var changed = false;
    for (final entry in _entries.entries) {
      final (query, cell) = entry.key;
      final cached = entry.value;
      var affected = false;
      final pages = cached.pages
          .map((page) {
            final items = page.items
                .where((point) => point.event.id != eventId)
                .toList();
            if (items.length == page.items.length) return page;
            affected = true;
            return (
              revision: null,
              items: List<EventMapPoint>.unmodifiable(items),
            );
          })
          .toList(growable: false);
      if (!affected) continue;
      _entries[entry.key] = (pages: pages, checkedAt: cached.checkedAt);
      _saveContents(query, cell, pages, complete: true);
      changed = true;
    }
    if (changed) _notifyChange();
  }

  void dispose() {
    _disposed = true;
    _updates.close();
  }

  MapCellContents cellContents(MapPointQuery query, MapCell cell) =>
      (_trees[query] ?? _emptyTree).read(cell);

  int observedOrder(MapPointQuery query, EventMapPoint point) =>
      _trees[query]?.observedOrder(point) ?? 0;

  bool hasCoverage(MapPointQuery query, Set<MapCell> cells) => cells.every(
    (cell) =>
        !query.needsCell(cell) ||
        _trees[query]?.coverage(cell, (_) => true) != null,
  );

  bool _isFresh(MapPointQuery query, MapCell cell) {
    final entry = _entries[(query, cell)];
    return entry != null && _now().difference(entry.checkedAt) <= _freshFor;
  }

  List<MapCell>? _freshCoverage(MapPointQuery query, MapCell cell) =>
      _trees[query]?.coverage(cell, (source) => _isFresh(query, source));

  void _saveContents(
    MapPointQuery query,
    MapCell cell,
    List<_CellPage> pages, {
    required bool complete,
  }) {
    final points = <String, EventMapPoint>{
      for (final page in pages)
        for (final point in page.items)
          if (mapCellAt(cell.zoom, point.latitude, point.longitude) == cell)
            point.event.id: point,
    };
    _trees
        .putIfAbsent(query, MapCellTree.new)
        .write(cell, points.values.toList(growable: false), complete: complete);
  }

  void _removeContents(MapPointQuery query, MapCell cell) {
    final tree = _trees[query];
    if (tree == null) return;
    tree.write(cell, null);
    if (tree.isEmpty) _trees.remove(query);
  }

  Future<void> ensure(
    MapPointQuery query,
    Set<MapCell> cells, {
    bool Function()? stillNeeded,
    bool prefetch = false,
  }) async {
    final gaps = <MapCell>{};
    for (final cell in cells) {
      if (!query.needsCell(cell)) continue;
      final sources = _freshCoverage(query, cell);
      if (sources == null) {
        gaps.addAll(
          _trees[query]?.missingCoverage(
                cell,
                (source) => _isFresh(query, source),
              ) ??
              [cell],
        );
      } else {
        for (final source in sources) {
          final key = (query, source);
          final entry = _entries.remove(key);
          if (entry != null) _entries[key] = entry;
        }
      }
    }
    final work = gaps.toList(growable: false);
    final batchSize = prefetch ? 1 : _parallelism;
    for (var start = 0; start < work.length; start += batchSize) {
      if (_disposed || stillNeeded?.call() == false) return;
      await Future.wait(
        work
            .skip(start)
            .take(batchSize)
            .map((cell) => _ensureCell(query, cell, stillNeeded)),
      );
    }
  }

  Future<void> _ensureCell(
    MapPointQuery query,
    MapCell cell,
    bool Function()? stillNeeded,
  ) async {
    while (!_disposed && stillNeeded?.call() != false) {
      final generation = _generation;
      final request = (generation, query, cell);
      for (final entry in _pending.entries) {
        final (version, scope, area) = entry.key;
        if (version == generation &&
            scope == query &&
            mapCellContains(area, cell)) {
          return entry.value;
        }
      }
      if (_freshCoverage(query, cell) != null) return;
      if (_pending.length < _parallelism) {
        return _pending[request] = _fetch(query, cell, generation).whenComplete(
          () {
            _pending.remove(request);
            if (!_disposed &&
                generation == _generation &&
                _partial.remove((query, cell))) {
              _removeContents(query, cell);
              _notifyChange();
            }
          },
        );
      }
      await Future.any(
        _pending.values.map(
          (future) => future.then<void>((_) {}, onError: (Object _) {}),
        ),
      );
    }
  }

  Future<void> _fetch(MapPointQuery query, MapCell cell, int generation) async {
    final key = (query, cell);
    final area = mapCellViewport(cell);
    final old = _entries[key]?.pages ?? const <_CellPage>[];
    final next = <_CellPage>[];
    final seenCursors = <String>{};
    final publishPartial = !_entries.containsKey(key);
    String? cursor;
    do {
      final prior = next.length < old.length ? old[next.length] : null;
      final reply = await _repository.points(
        query,
        area,
        cursor: cursor,
        revision: prior?.revision,
      );
      if (_disposed || generation != _generation) return;
      if (reply.unchanged &&
          (prior == null || prior.revision != reply.revision)) {
        throw const FormatException('Не удалось обновить область карты.');
      }
      next.add(
        reply.unchanged
            ? prior!
            : (revision: reply.revision, items: List.unmodifiable(reply.items)),
      );
      cursor = reply.nextCursor;
      if (cursor != null && !seenCursors.add(cursor)) {
        throw const FormatException('Не удалось загрузить область карты.');
      }
      if (cursor != null && publishPartial) {
        _partial.add(key);
        _saveContents(query, cell, next, complete: false);
        _notifyChange();
      }
    } while (cursor != null);

    final hadPartial = _partial.remove(key);
    _entries.remove(key);
    _entries[key] = (pages: next, checkedAt: _now());
    final changed =
        hadPartial ||
        next.length != old.length ||
        next.indexed.any(
          (page) => !identical(page.$2.items, old[page.$1].items),
        );
    if (changed) _saveContents(query, cell, next, complete: true);
    var evicted = false;
    while (_entries.length > _capacity) {
      final evictedKey = _entries.keys.first;
      _entries.remove(evictedKey);
      _removeContents(evictedKey.$1, evictedKey.$2);
      evicted = true;
    }
    if (changed || evicted) _notifyChange();
  }

  void _notifyChange() {
    _revision++;
    _updates.add(null);
  }
}
