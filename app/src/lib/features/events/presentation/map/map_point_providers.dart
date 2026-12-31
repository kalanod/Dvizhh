import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_providers.dart';
import '../../../auth/presentation/session_provider.dart';
import '../../data/api_map_point_repository.dart';
import '../../data/map_point_cache.dart';
import '../../domain/event_repository.dart';
import '../../domain/map_points.dart';
import '../discovery_options.dart';
import 'event_map_surface.dart';

final mapPointCacheProvider = Provider<MapPointCache>((ref) {
  ref.watch(sessionProvider.select((session) => session.value?.id));
  final cache = MapPointCache(
    ApiMapPointRepository(ref.watch(apiClientProvider)),
  );
  ref.onDispose(cache.dispose);
  return cache;
});

final mapPointUpdatesProvider = StreamProvider.autoDispose<void>(
  (ref) => ref.watch(mapPointCacheProvider).updates,
);

typedef MapCellDemand = ({Set<MapCell> visible, Set<MapCell> surrounding});

final mapCellDemandProvider =
    NotifierProvider<MapCellDemandController, MapCellDemand?>(
      MapCellDemandController.new,
    );

class MapCellDemandController extends Notifier<MapCellDemand?> {
  MapViewport? _previousViewport;
  MapCellWindow? _window;

  @override
  MapCellDemand? build() => null;

  void move(MapViewport viewport, MapCellWindow window) {
    final previous = _previousViewport;
    _previousViewport = viewport;
    if (identical(_window, window)) return;
    _window = window;
    final visible = window.visible;
    final surrounding = window.surrounding;
    final latitude = viewport.latitude;
    final longitude = viewport.longitude;
    final halfWidth = ((viewport.east - viewport.west) % 360) / 2;
    final halfHeight = (viewport.north - viewport.south) / 2;
    final aheadLatitude =
        latitude +
        _heading(latitude - (previous?.latitude ?? latitude)) * halfHeight;
    final aheadLongitude =
        longitude +
        _heading(
              normalizeLongitude(
                longitude - (previous?.longitude ?? longitude),
              ),
            ) *
            halfWidth;
    state = (
      visible: _nearestFirst(visible, latitude, longitude),
      surrounding: _nearestFirst(surrounding, aheadLatitude, aheadLongitude),
    );
  }

  double _heading(double delta) => delta.abs() < .000001 ? 0 : delta.sign;

  Set<MapCell> _nearestFirst(
    Set<MapCell> cells,
    double latitude,
    double longitude,
  ) {
    double distance(MapCell cell) {
      final center = mapCellViewport(cell);
      final dy =
          (center.latitude - latitude).abs() / (center.north - center.south);
      final dx =
          normalizeLongitude(center.longitude - longitude).abs() /
          (center.east - center.west);
      return dx * dx + dy * dy;
    }

    final ordered = cells.toList()
      ..sort((a, b) => distance(a).compareTo(distance(b)));
    return ordered.toSet();
  }
}

MapPointQuery mapPointQuery(DiscoveryOptions options) => (
  filters: options.focus == null
      ? options.query
      : eventOccurrenceQuery(options.focus!.target),
  origin: options.focus == null && options.query.sort == 'distance'
      ? options.origin ?? defaultMapCenter
      : null,
);
