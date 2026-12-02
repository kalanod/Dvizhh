import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/async_content.dart';
import '../../../design_system/action_button.dart';
import '../../auth/presentation/session_provider.dart';
import '../../my_events/domain/my_events_repository.dart';
import '../../my_events/presentation/my_events_providers.dart';
import 'event_card.dart';
import 'event_organizer.dart';
import 'event_providers.dart';
import 'event_time.dart';
import 'participation_actions.dart';

class EventDetailScreen extends ConsumerWidget {
  const EventDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final event = ref.watch(eventDetailProvider(id));
    return Scaffold(
      appBar: AppBar(title: const Text('Событие')),
      body: AsyncContent(
        value: event,
        retry: () => ref.invalidate(eventDetailProvider(id)),
        builder: (value) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (value.coverUrl case final url?)
              EventCover(url: url, height: 220),
            Text(value.title, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 12),
            Text(eventDateLabel(context, value)),
            if (value.status == 'DRAFT') const Text('Черновик'),
            if (value.status == 'CANCELLED') const Text('Событие отменено'),
            if (value.priceMin case final price?)
              Text(
                '$price${value.priceMax == null ? '' : '–${value.priceMax}'} ${value.currency ?? ''}'
                    .trim(),
              )
            else
              const Text('Бесплатно'),
            if (value.place case final place? when place.label.isNotEmpty)
              Text(place.label),
            if (value.tags.isNotEmpty)
              Wrap(
                spacing: 8,
                children: [
                  for (final tag in value.tags) Chip(label: Text(tag.label)),
                ],
              ),
            const SizedBox(height: 16),
            Text(value.description),
            if (value.organizerId case final organizer?)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => context.pushNamed(
                    'userProfile',
                    pathParameters: {'id': organizer},
                  ),
                  child: const Text('Профиль организатора'),
                ),
              ),
            EventOrganizer(event: value),
            ParticipationActions(event: value),
            ActionButton(
              key: const ValueKey('favorite'),
              label: value.isFavorite ? 'Убрать из сохранённых' : 'Сохранить',
              action: () async {
                var account = ref.read(sessionProvider).value;
                if (account == null) {
                  final signedIn = await context.pushNamed<bool>('login');
                  if (!context.mounted || signedIn != true) return;
                  account = ref.read(sessionProvider).value;
                }
                if (account == null) return;
                await ref
                    .read(myEventsRepositoryProvider)
                    .setFavorite(account.id, id, !value.isFavorite);
                if (!context.mounted) return;
                ref.invalidate(eventDetailProvider(id));
                ref.invalidate(
                  personalEventsProvider((
                    userId: account.id,
                    list: PersonalEventList.favorites,
                  )),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
