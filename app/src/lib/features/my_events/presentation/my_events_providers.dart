import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_providers.dart';
import '../../events/domain/event.dart';
import '../data/api_my_events_repository.dart';
import '../data/personal_tab_preference_store.dart';
import '../domain/my_events_repository.dart';

final myEventsRepositoryProvider = Provider<MyEventsRepository>((ref) {
  return ApiMyEventsRepository(ref.watch(apiClientProvider));
});

final personalTabPreferenceStoreProvider = Provider(
  (ref) => const PersonalTabPreferenceStore(),
);

final defaultPersonalTabProvider = FutureProvider.autoDispose
    .family<PersonalEventList, String>(
      (ref, userId) =>
          ref.watch(personalTabPreferenceStoreProvider).read(userId),
      retry: (_, _) => null,
    );

typedef PersonalListKey = ({String userId, PersonalEventList list});

final personalEventsProvider = AsyncNotifierProvider.autoDispose
    .family<PersonalEvents, List<Event>, PersonalListKey>(PersonalEvents.new);

class PersonalEvents extends AsyncNotifier<List<Event>> {
  PersonalEvents(this.key);
  final PersonalListKey key;
  static const pageSize = 20;

  @override
  Future<List<Event>> build() => ref
      .watch(myEventsRepositoryProvider)
      .list(key.userId, key.list, limit: pageSize);

  Future<bool> loadMore() async {
    final current = state.asData?.value;
    if (current == null) return false;
    final page = await ref
        .read(myEventsRepositoryProvider)
        .list(key.userId, key.list, offset: current.length, limit: pageSize);
    if (ref.mounted && identical(state.asData?.value, current)) {
      state = AsyncData([...current, ...page]);
    }
    return page.length == pageSize;
  }
}
