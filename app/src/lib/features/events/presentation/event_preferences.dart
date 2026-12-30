import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../auth/presentation/session_provider.dart';
import '../../my_events/domain/my_events_repository.dart';
import '../../my_events/presentation/my_events_providers.dart';
import 'event_providers.dart';

enum EventPreference { favorite, dismissed }

Future<void> updateEventPreference(
  BuildContext context,
  WidgetRef ref,
  String eventId,
  EventPreference preference, {
  bool enabled = true,
}) async {
  var account = ref.read(sessionProvider).value;
  if (account == null) {
    final signedIn = await context.pushNamed<bool>('login');
    if (!context.mounted || signedIn != true) return;
    account = ref.read(sessionProvider).value;
  }
  if (account == null) return;

  final repository = ref.read(myEventsRepositoryProvider);
  final event = switch (preference) {
    EventPreference.favorite => await repository.setFavorite(
      account.id,
      eventId,
      enabled,
    ),
    EventPreference.dismissed => await repository.setDismissed(
      account.id,
      eventId,
      enabled,
    ),
  };
  if (!context.mounted || ref.read(sessionProvider).value?.id != account.id) {
    return;
  }
  ref.invalidate(eventDetailProvider(eventId));
  ref.invalidate(
    personalEventsProvider((
      userId: account.id,
      list: PersonalEventList.favorites,
    )),
  );
  ref
      .read(eventFeedProvider.notifier)
      .reload(
        removedEventId:
            preference == EventPreference.dismissed &&
                enabled &&
                event.organizerId != account.id
            ? eventId
            : null,
      );
}
