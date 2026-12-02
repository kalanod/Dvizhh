import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_providers.dart';
import '../../auth/presentation/session_provider.dart';
import '../data/api_event_repository.dart';
import '../domain/event_repository.dart';
import 'discovery_options.dart';

final eventRepositoryProvider = Provider<EventRepository>((ref) {
  return ApiEventRepository(ref.watch(apiClientProvider));
});

final eventTagsProvider = FutureProvider.autoDispose((ref) {
  return ref.watch(eventRepositoryProvider).tags();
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

typedef FeedState = ({EventPage page, bool loadingMore, Object? pageError});

final eventFeedProvider = AsyncNotifierProvider<EventFeed, FeedState>(
  EventFeed.new,
);

final allEventFeedProvider =
    AsyncNotifierProvider.autoDispose<EventFeed, FeedState>(
      () => EventFeed(allEvents: true),
    );

class EventFeed extends AsyncNotifier<FeedState> {
  EventFeed({this.allEvents = false});

  final bool allEvents;

  DiscoveryOptions _scope(DiscoveryOptions options) => allEvents
      ? (
          query: options.query,
          origin: options.origin,
          viewport: null,
          selectionToken: null,
        )
      : options;

  @override
  Future<FeedState> build() async {
    final repository = ref.watch(eventRepositoryProvider);
    final viewerId = ref.watch(
      sessionProvider.select((session) => session.value?.id),
    );
    final options = ref.watch(discoveryOptionsProvider.select(_scope));
    return (
      page: await _discover(repository, options, viewerId: viewerId),
      loadingMore: false,
      pageError: null,
    );
  }

  Future<EventPage> _discover(
    EventRepository repository,
    DiscoveryOptions options, {
    String? cursor,
    String? viewerId,
  }) => repository.discover(
    viewerId: viewerId,
    cursor: cursor,
    query: options.query,
    includeMap: !allEvents && cursor == null,
    viewport: options.viewport,
    selectionToken: options.selectionToken,
    origin: options.origin,
  );

  Future<void> more() async {
    final visible = state.asData?.value;
    if (visible == null ||
        visible.page.nextCursor == null ||
        visible.loadingMore ||
        state.isLoading) {
      return;
    }
    final current = visible.page;
    final loading = (page: current, loadingMore: true, pageError: null);
    state = AsyncData(loading);
    try {
      final result = await _discover(
        ref.read(eventRepositoryProvider),
        _scope(ref.read(discoveryOptionsProvider)),
        cursor: current.nextCursor,
        viewerId: ref.read(sessionProvider).value?.id,
      );
      if (!ref.mounted || state.isLoading || state.value != loading) return;
      final items = {
        for (final event in [...current.events, ...result.events])
          event.id: event,
      };
      state = AsyncData((
        page: (
          events: items.values.toList(),
          nextCursor: result.nextCursor,
          markers: current.markers,
        ),
        loadingMore: false,
        pageError: null,
      ));
    } catch (error) {
      if (!ref.mounted || state.isLoading || state.value != loading) return;
      if (error is ApiFailure && error.status == 409) {
        reload();
        return;
      }
      state = AsyncData((page: current, loadingMore: false, pageError: error));
    }
  }

  void reload() {
    if (allEvents ||
        !ref.read(discoveryOptionsProvider.notifier).clearCluster()) {
      ref.invalidateSelf();
    }
  }
}
