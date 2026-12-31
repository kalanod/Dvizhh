import 'dart:async';

import 'package:dvizzh_app/features/events/data/event_dto.dart';
import 'package:dvizzh_app/features/events/data/map_point_cache.dart';
import 'package:dvizzh_app/features/events/domain/event.dart';
import 'package:dvizzh_app/features/events/domain/event_repository.dart';
import 'package:dvizzh_app/features/events/domain/map_cell_tree.dart';
import 'package:dvizzh_app/features/events/domain/map_points.dart';
import 'package:dvizzh_app/features/events/domain/map_discovery_projection.dart';
import 'package:dvizzh_app/features/events/presentation/map/map_discovery_controller.dart';
import 'package:dvizzh_app/features/events/presentation/event_place_actions.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';

import '../../support/mock/mock_server.dart';

const _query = (filters: defaultEventQuery, origin: null);

MapViewport _area({
  double west = 30.20,
  double east = 30.42,
  double zoom = 12,
}) => (
  west: west,
  east: east,
  south: 59.86,
  north: 60.02,
  latitude: 59.94,
  longitude: (west + east) / 2,
  zoom: zoom,
);

class _Points implements MapPointRepository {
  final requests = <({MapViewport area, String? cursor, String? revision})>[];
  List<List<EventMapPoint>> pages = [const <EventMapPoint>[]];
  Future<void>? nextPageReady;
  final secondPageRequested = Completer<void>();

  @override
  Future<EventMapPointPage> points(
    MapPointQuery query,
    MapViewport area, {
    String? revision,
    String? cursor,
  }) async {
    requests.add((area: area, cursor: cursor, revision: revision));
    final index = cursor == null ? 0 : int.parse(cursor);
    if (index == 1 && nextPageReady != null) {
      secondPageRequested.complete();
      await nextPageReady;
    }
    final items = pages[index];
    final version = items.map((item) => item.event.id).join(',');
    final unchanged = revision == version;
    final EventMapPointPage reply = (
      items: unchanged ? const <EventMapPoint>[] : items,
      revision: version,
      unchanged: unchanged,
      nextCursor: index + 1 == pages.length ? null : '${index + 1}',
    );
    return reply;
  }
}

EventMapPoint _point(String id, double latitude, double longitude, int rank) =>
    (
      event: decodeEvent(MockServer().eventFor(id, null)),
      latitude: latitude,
      longitude: longitude,
      borderColor: null,
      shape: 'circle',
      isPast: false,
      rank: [rank],
    );

class _CountingCache extends MapPointCache {
  _CountingCache(super.repository);
  int reads = 0;
  int coverageChecks = 0;

  @override
  MapCellContents cellContents(MapPointQuery query, MapCell cell) {
    reads++;
    return super.cellContents(query, cell);
  }

  @override
  bool hasCoverage(MapPointQuery query, Set<MapCell> cells) {
    coverageChecks++;
    return super.hasCoverage(query, cells);
  }
}

void main() {
  test('Android maps receive the coordinates and intact address', () {
    const place = EventPlace(
      address: 'A & B #2',
      latitude: 59.94,
      longitude: 30.31,
    );
    final uri = externalPlaceUri(place, TargetPlatform.android);
    expect(uri.scheme, 'geo');
    expect(uri.queryParameters['q'], '59.94,30.31(A & B #2)');
  });

  test(
    'Panning inside the same tiles updates rows without reading tiles again',
    () async {
      final point = _point('event-1', 59.94, 30.31, 0);
      final cache = _CountingCache(
        _Points()
          ..pages = [
            [point],
          ],
      );
      addTearDown(cache.dispose);
      final controller = MapDiscoveryController();
      MapDiscoverySnapshot read(double west) => controller.snapshot(
        viewport: _area(west: west),
        query: _query,
        cache: cache,
      );
      final window = controller.windowFor(_area(west: 30.25));
      expect(read(30.25).rows, isEmpty);
      await cache.ensure(_query, window.visible);
      final initial = read(30.25);
      expect(initial.rows.single.id, 'event-1');
      expect(initial.covered, isTrue);
      final before = cache.reads;
      for (var i = 0; i <= 120; i++) {
        final result = read(30.25 + i / 1000);
        expect(result.markers, same(initial.markers));
        expect(result.rows.length, i <= 60 ? 1 : 0);
      }
      expect(controller.windowFor(_area(west: 30.37)), same(window));
      expect(cache.reads, before);
      expect(cache.coverageChecks, 2);
      expect(read(30.25).rows, isNotEmpty);
      cache.removeEvent('event-1');
      expect(read(30.25).markers, isEmpty);
      expect(cache.reads, greaterThan(before));
      final afterRemoval = cache.reads;
      read(30.20);
      expect(cache.reads, greaterThan(afterRemoval));
    },
  );

  test(
    'The buffered window wraps at the date line without duplicate columns',
    () {
      final window = MapCellWindow(_area(west: 179.99, east: -179.99, zoom: 5));
      expect(window.visible.map((cell) => cell.x).toSet(), {0, 7});
      expect(window.surrounding.intersection(window.visible), isEmpty);
      expect(window.visible.union(window.surrounding), window.buffered);
    },
  );

  test(
    'A parent merges the cached rank of events from different children',
    () async {
      final parent = mapCellAt(10, 59.94, 30.31);
      final children = mapCellChildren(parent).toList();
      final north = mapCellViewport(children.first);
      final south = mapCellViewport(children.last);
      final first = _point('event-1', north.latitude, north.longitude, 5);
      final second = _point('event-2', south.latitude, south.longitude, 1);
      final repository = _Points()
        ..pages = [
          [first, second],
        ];
      final cache = MapPointCache(repository);
      addTearDown(cache.dispose);
      await cache.ensure(_query, children.toSet());
      final area = mapCellViewport(parent);
      final controller = MapDiscoveryController();
      controller.snapshot(
        viewport: (
          west: area.west,
          east: area.east,
          north: area.north,
          south: area.south,
          longitude: area.longitude,
          latitude: area.latitude,
          zoom: 13,
        ),
        query: _query,
        cache: cache,
      );
      final snapshot = controller.snapshot(
        viewport: (
          west: area.west,
          east: area.east,
          north: area.north,
          south: area.south,
          longitude: area.longitude,
          latitude: area.latitude,
          zoom: 12,
        ),
        query: _query,
        cache: cache,
      );
      expect(snapshot.rows.map((event) => event.id), ['event-2', 'event-1']);
      expect(repository.requests, hasLength(4));
    },
  );

  test(
    'Four complete children cover their parent with no parent request',
    () async {
      final event = _point('event-1', 59.94, 30.31, 0);
      final repository = _Points()
        ..pages = [
          [event],
        ];
      final cache = MapPointCache(repository);
      addTearDown(cache.dispose);
      final parent = mapCellAt(10, event.latitude, event.longitude);
      final children = mapCellChildren(parent).toList();
      await cache.ensure(_query, children.take(3).toSet());
      expect(cache.hasCoverage(_query, {parent}), isFalse);
      await cache.ensure(_query, {parent});
      expect(cache.hasCoverage(_query, {parent}), isTrue);
      expect(repository.requests, hasLength(4));
      expect(repository.requests.last.area, mapCellViewport(children.last));
      await cache.ensure(_query, {parent});
      expect(repository.requests, hasLength(4));
      expect(cache.cellContents(_query, parent).points, [event]);
    },
  );

  test('Replacing a quadrant preserves neighboring cell snapshots', () {
    final event = _point('event-1', 59.94, 30.31, 0);
    final parent = mapCellAt(10, event.latitude, event.longitude);
    final target = mapCellAt(11, event.latitude, event.longitude);
    final neighbor = mapCellChildren(parent)
        .firstWhere((cell) => cell != target);
    final tree = MapCellTree()..write(parent, [event], complete: true);
    final unchanged = tree.read(neighbor);
    expect(tree.read(target).points, [event]);
    tree.write(target, [], complete: true);
    expect(tree.read(parent).points, isEmpty);
    expect(tree.read(neighbor), same(unchanged));
    tree.write(parent, [event], complete: true);
    expect(tree.read(target).points, [event]);
  });

  test(
    'Pan and zoom reuse warmed group payloads and keep stable zoom boundaries',
    () async {
      final first = _point('event-1', 59.94, 30.31, 0);
      final second = _point('event-2', 59.937, 30.316, 1);
      final repository = _Points()
        ..pages = [
          [first, second],
        ];
      final cache = MapPointCache(repository);
      addTearDown(cache.dispose);
      final parent = mapCellAt(10, first.latitude, first.longitude);
      await cache.ensure(_query, {parent});
      final controller = MapDiscoveryController();
      MapDiscoverySnapshot snapshot(MapViewport view) =>
          controller.snapshot(viewport: view, query: _query, cache: cache);

      final original = snapshot(_area(zoom: 12.95));
      final group = original.markers.single;
      expect(group.count, 2);
      final barelyZoomed = snapshot(_area(zoom: 13.03));
      expect(barelyZoomed.markers, same(original.markers));
      expect(barelyZoomed.members[group.id], same(original.members[group.id]));
      final close = snapshot(_area(zoom: 16));
      expect(close.rows, same(original.rows));
      expect(
        close.markers.map((marker) => marker.eventId),
        unorderedEquals(['event-1', 'event-2']),
      );
      expect(
        snapshot(_area(west: 30.32, east: 30.50, zoom: 12.95)).rows,
        isEmpty,
      );
      final returned = snapshot(_area(zoom: 12.95));
      expect(returned.members[group.id], same(original.members[group.id]));
      expect(returned.rows.map((event) => event.id), [
        first.event.id,
        second.event.id,
      ]);
      expect(repository.requests, hasLength(1));
    },
  );

  test(
    'First page is usable before a dense cell has complete coverage',
    () async {
      final first = _point('event-1', 59.94, 30.31, 0);
      final second = _point('event-2', 59.937, 30.316, 1);
      final release = Completer<void>();
      final repository = _Points()
        ..pages = [
          [first],
          [second],
        ]
        ..nextPageReady = release.future;
      final cache = MapPointCache(repository);
      addTearDown(cache.dispose);
      final cell = mapCellAt(10, first.latitude, first.longitude);
      final load = cache.ensure(_query, {cell});
      await repository.secondPageRequested.future;
      expect(cache.hasCoverage(_query, {cell}), isFalse);
      expect(cache.cellContents(_query, cell).points, [first]);
      release.complete();
      await load;
      expect(cache.hasCoverage(_query, {cell}), isTrue);
      expect(cache.cellContents(_query, cell).points, [first, second]);
    },
  );

  test('Rows are correct when crossing and leaving the antimeridian', () {
    final western = _point('event-1', 59.94, -179.95, 0);
    final eastern = _point('event-2', 59.94, 179.85, 1);
    final middle = _point('event-3', 59.94, 178.90, 2);
    final initial = _area(west: 179.80, east: -179.90, zoom: 16);
    final projection = MapDiscoveryProjection([
      western,
      eastern,
      middle,
    ], initial);
    List<String> ids(MapViewport area) =>
        projection.rows(area, null).map((row) => row.event.id).toList();
    expect(ids(initial), ['event-1', 'event-2']);
    expect(ids(_area(west: 179.90, east: -179.80, zoom: 16)), ['event-1']);
    expect(ids(_area(west: 178.85, east: 179.90, zoom: 16)), [
      'event-2',
      'event-3',
    ]);
    expect(ids(initial), ['event-1', 'event-2']);
  });

  test(
    'Visible membership follows both moving edges and reuses unchanged rows',
    () {
      final first = _point('event-1', 59.94, 30.31, 0);
      final second = _point('event-2', 59.93, 30.39, 1);
      final third = _point('event-3', 59.92, 30.47, 2);
      final initial = _area(west: 30.28, east: 30.43, zoom: 16);
      final projection = MapDiscoveryProjection([
        first,
        second,
        third,
      ], initial);
      final rows = projection.rows(initial, null);
      expect(rows.map((row) => row.event.id), ['event-1', 'event-2']);
      expect(
        projection.rows(_area(west: 30.29, east: 30.44, zoom: 16), null),
        same(rows),
      );
      final shifted = _area(west: 30.34, east: 30.50, zoom: 16);
      expect(projection.rows(shifted, null).map((row) => row.event.id), [
        'event-2',
        'event-3',
      ]);
      expect(projection.rows(initial, null), rows);
    },
  );

  test(
    'Date and title ordering reuse the same complete geographic cell',
    () async {
      final first = _point('event-1', 59.94, 30.31, 0);
      final repository = _Points()
        ..pages = [
          [first],
        ];
      final cache = MapPointCache(repository);
      addTearDown(cache.dispose);
      final cell = mapCellAt(10, first.latitude, first.longitude);
      for (final sort in ['novelty', 'title', 'start']) {
        final query = (
          origin: null,
          filters: (
            text: '',
            tagId: 'tag-1',
            dateFrom: null,
            dateTo: null,
            scope: defaultEventQuery.scope,
            availableOnly: false,
            sort: sort,
          ),
        );
        await cache.ensure(query.dataQuery, {cell});
        expect(cache.hasCoverage(query.dataQuery, {cell}), isTrue);
      }
      expect(repository.requests, hasLength(1));
    },
  );

  test(
    'Pan and return to cached cells only request newly opened geography',
    () async {
      final repository = _Points();
      final cache = MapPointCache(repository);
      addTearDown(cache.dispose);
      final window = MapCellWindow(_area());
      final initial = window.visible;
      final halo = window.buffered;
      await cache.ensure(_query, initial);
      expect(repository.requests, hasLength(initial.length));
      await cache.ensure(_query, window.surrounding);
      expect(repository.requests, hasLength(halo.length));
      final shifted = MapCellWindow(_area(west: 30.42, east: 30.80)).visible;
      await cache.ensure(_query, shifted);
      expect(repository.requests, hasLength(halo.union(shifted).length));
      await cache.ensure(_query, initial);
      expect(repository.requests, hasLength(halo.union(shifted).length));
    },
  );

  test(
    'Zoom reuses a complete fresh parent cell without loading children',
    () async {
      final event = _point('event-1', 59.94, 30.31, 0);
      final repository = _Points()
        ..pages = [
          [event],
        ];
      final cache = MapPointCache(repository);
      addTearDown(cache.dispose);
      final parent = mapCellAt(10, event.latitude, event.longitude);
      final child = mapCellAt(13, event.latitude, event.longitude);
      await cache.ensure(_query, {parent});
      expect(cache.cellContents(_query, child).points, [event]);
      await cache.ensure(_query, {child});
      expect(repository.requests, hasLength(1));
    },
  );

  test(
    'A dense cell revalidates each page and replaces removed points',
    () async {
      final first = _point('event-1', 59.94, 30.31, 0);
      final second = _point('event-2', 59.937, 30.316, 1);
      final repository = _Points()
        ..pages = [
          [first],
          [second],
        ];
      final cache = MapPointCache(repository);
      addTearDown(cache.dispose);
      final cell = mapCellAt(10, first.latitude, first.longitude);
      await cache.ensure(_query, {cell});
      expect(cache.cellContents(_query, cell).points, [first, second]);

      cache.expire();
      await cache.ensure(_query, {cell});
      expect(repository.requests.skip(2).map((page) => page.revision), [
        'event-1',
        'event-2',
      ]);
      expect(cache.cellContents(_query, cell).points, [first, second]);

      repository.pages = [
        [first],
      ];
      cache.expire();
      await cache.ensure(_query, {cell});
      expect(cache.cellContents(_query, cell).points, [first]);
    },
  );

  test('Same zoom keeps group ID and center even as a point crosses the screen edge', () {
    final first = _point('event-1', 59.94, 30.31, 0);
    final second = _point('event-2', 59.937, 30.316, 1);
    final cluster = MapDiscoveryProjection([
      first,
      second,
    ], _area()).groups.single;
    final panned = MapDiscoveryProjection([
      second,
      first,
    ], _area(west: 30.314)).groups.single;
    expect(panned.marker, cluster.marker);
    expect(panned.points, [second, first]);
    final zoomed = MapDiscoveryProjection([
      first,
      second,
    ], _area(zoom: 16)).groups;
    expect(
      zoomed.map((entry) => entry.marker.eventId),
      unorderedEquals(['event-1', 'event-2']),
    );
  });
}
