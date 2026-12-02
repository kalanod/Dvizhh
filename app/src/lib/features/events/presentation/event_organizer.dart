import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/action_button.dart';
import '../../../design_system/async_content.dart';
import '../../auth/presentation/session_provider.dart';
import '../domain/event.dart';
import 'event_editor_providers.dart';
import 'event_providers.dart';

class EventOrganizer extends ConsumerWidget {
  const EventOrganizer({super.key, required this.event});
  final Event event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(sessionProvider).value;
    if (account == null || account.id != event.organizerId) {
      return const SizedBox.shrink();
    }
    final changesAllowed =
        event.status == 'DRAFT' || event.status == 'PUBLISHED';
    return Wrap(
      spacing: 8,
      children: [
        if (changesAllowed)
          TextButton(
            onPressed: () => context.pushNamed(
              'editEvent',
              pathParameters: {'id': event.id},
            ),
            child: Text(
              event.status == 'DRAFT' ? 'Открыть черновик' : 'Редактировать',
            ),
          ),
        if (event.status == 'PUBLISHED') ...[
          if (event.joinPolicy != 'EXTERNAL')
            TextButton(
              onPressed: () => context.pushNamed(
                'sendInvites',
                pathParameters: {'id': event.id},
              ),
              child: const Text('Приглашения на событие'),
            ),
          TextButton(
            onPressed: () => context.pushNamed(
              'eventRequests',
              pathParameters: {'id': event.id},
            ),
            child: const Text('Участники и заявки'),
          ),
          ActionButton(
            label: 'Отменить событие',
            action: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Отменить событие?'),
                  content: const Text(
                    'Участники получат уведомление об отмене.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Назад'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Отменить событие'),
                    ),
                  ],
                ),
              );
              if (!context.mounted || confirmed != true) return;
              await ref.read(eventEditorProvider).cancel(event.id, account.id);
              if (context.mounted) {
                refreshEventEditorData(ref, event.id, account.id);
              }
            },
          ),
        ],
      ],
    );
  }
}

class EventRequestsScreen extends ConsumerWidget {
  const EventRequestsScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('Участники и заявки')),
    body: AsyncContent(
      value: ref.watch(eventDetailProvider(id)),
      retry: () => ref.invalidate(eventDetailProvider(id)),
      builder: (event) {
        final account = ref.watch(sessionProvider).value;
        if (account == null || event.organizerId != account.id) {
          return const Center(child: Text('Этот экран доступен организатору.'));
        }
        final provider = eventParticipantsProvider(id);
        return AsyncContent(
          value: ref.watch(provider),
          retry: () => ref.invalidate(provider),
          builder: (people) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (people.isEmpty) const Text('Пока нет участников и заявок.'),
              for (final person in people)
                Card(
                  child: ListTile(
                    title: Text(person.displayName),
                    subtitle: person.status == 'REQUESTED'
                        ? Wrap(
                            spacing: 8,
                            children: [
                              for (final (label, accept) in [
                                ('Принять', true),
                                ('Отклонить', false),
                              ])
                                ActionButton(
                                  label: label,
                                  action: () async {
                                    await ref
                                        .read(eventEditorProvider)
                                        .review(
                                          id,
                                          person.userId,
                                          account.id,
                                          accept,
                                        );
                                    if (!context.mounted) return;
                                    ref.invalidate(provider);
                                    refreshEventEditorData(ref, id, account.id);
                                  },
                                ),
                            ],
                          )
                        : const Text('Участвует'),
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}
