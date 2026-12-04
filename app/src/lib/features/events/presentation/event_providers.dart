import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_providers.dart';
import '../../auth/presentation/session_provider.dart';
import '../data/api_event_repository.dart';
import '../domain/event_repository.dart';
import '../domain/map_points.dart';
import 'discovery_options.dart';
import 'map/map_point_providers.dart';

final eventRepositoryProvider = Provider<EventRepository>((ref) {
  return ApiEventRepository(ref.watch(apiClientProvider));
});

final eventTagCatalogProvider = FutureProvider.autoDispose((ref) {
  return ref.watch(eventRepositoryProvider).tagCatalog();
});

final participationTypesProvider = FutureProvider((ref) {
  return ref.watch(eventRepositoryProvider).participationTypes();
});

final eventDetailProvider = FutureProvider.autoDispose.family((ref, String id) {
  return ref
      .watch(eventRepositoryProvider)
      .get(
        id,
        viewerId: ref.watch(
          sessionProvider.select((session) => session.value?.id),
        ),
      );
});

final eventFeedProvider = AsyncNotifierProvider<EventFeed, void>(EventFeed.new);

class EventFeed extends AsyncNotifier<void> {
  @override
  Future<void> build() async {
    final query = ref.watch(
      discoveryOptionsProvider.select(
        (options) => mapPointQuery(options).dataQuery,
      ),
    );
    final cache = ref.watch(mapPointCacheProvider);
    final demand = ref.watch(mapCellDemandProvider);
    if (demand == null) return;
    bool stillNeeded() =>
        ref.mounted &&
        identical(ref.read(mapCellDemandProvider), demand) &&
        mapPointQuery(ref.read(discoveryOptionsProvider)).dataQuery == query &&
        identical(ref.read(mapPointCacheProvider), cache);

    await cache.ensure(query, demand.visible, stillNeeded: stillNeeded);
    if (!stillNeeded()) return;
    unawaited(
      _prefetch(
        () => cache.ensure(
          query,
          demand.surrounding,
          stillNeeded: stillNeeded,
          prefetch: true,
        ),
      ),
    );
  }

  Future<void> _prefetch(Future<void> Function() load) async {
    try {
      await load();
    } on Exception {
      // The visible request retries a cell if the camera moves into it.
    }
  }

  void reload({String? removedEventId}) {
    final cache = ref.read(mapPointCacheProvider);
    cache.expire();
    if (removedEventId != null) cache.removeEvent(removedEventId);
    ref.invalidateSelf();
  }
}
