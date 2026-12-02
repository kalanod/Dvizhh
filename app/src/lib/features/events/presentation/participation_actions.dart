import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../design_system/action_button.dart';
import '../../auth/presentation/session_provider.dart';
import '../../calendar/presentation/calendar_screen.dart';
import '../../my_events/domain/my_events_repository.dart';
import '../../my_events/presentation/my_events_providers.dart';
import '../domain/event.dart';
import 'event_providers.dart';

class ParticipationActions extends ConsumerWidget {
  const ParticipationActions({super.key, required this.event});
  final Event event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(sessionProvider).value;
    final status = event.participationStatus;
    final canLeave = status == 'GOING' || status == 'REQUESTED';
    final label = switch (status) {
      'GOING' => 'Участие подтверждено',
      'REQUESTED' => 'Заявка на рассмотрении',
      'REJECTED' => 'Заявка отклонена',
      _ => null,
    };
    final canJoin =
        status != 'REJECTED' &&
        (event.joinPolicy == 'OPEN' || event.joinPolicy == 'REQUEST');
    final registrationUrl = Uri.tryParse(event.registrationUrl ?? '');
    final onlineUrl = Uri.tryParse(event.onlineUrl ?? '');
    final displayJoin =
        event.status == 'PUBLISHED' && account?.id != event.organizerId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Участников: ${event.participantsCount}${event.capacity == null ? '' : ' / ${event.capacity}'}',
        ),
        if (label != null) Text(label),
        if (displayJoin && (canLeave || canJoin))
          ActionButton(
            key: const ValueKey('participation'),
            label: canLeave
                ? (status == 'GOING' ? 'Отменить участие' : 'Отозвать заявку')
                : (event.joinPolicy == 'REQUEST'
                      ? 'Подать заявку'
                      : 'Участвовать'),
            action: () async {
              var viewer = ref.read(sessionProvider).value;
              if (viewer == null) {
                final signedIn = await context.pushNamed<bool>('login');
                if (!context.mounted || signedIn != true) return;
                viewer = ref.read(sessionProvider).value;
              }
              if (viewer == null || viewer.id == event.organizerId) return;
              final repository = ref.read(eventRepositoryProvider);
              if (canLeave) {
                await repository.leave(event.id, viewer.id);
              } else {
                await repository.join(event.id, viewer.id);
              }
              if (!context.mounted) return;
              ref.invalidate(eventDetailProvider(event.id));
              ref.invalidate(calendarProvider(viewer.id));
              ref.invalidate(
                personalEventsProvider((
                  userId: viewer.id,
                  list: PersonalEventList.participating,
                )),
              );
              ref.invalidate(
                personalEventsProvider((
                  userId: viewer.id,
                  list: PersonalEventList.requested,
                )),
              );
            },
          )
        else if (displayJoin && event.joinPolicy == 'INVITE_ONLY' && !canLeave)
          const Text('Участие по приглашению'),
        if (displayJoin &&
            event.joinPolicy == 'EXTERNAL' &&
            _canOpen(registrationUrl))
          ActionButton(
            label: 'Открыть регистрацию',
            action: () => _open(registrationUrl!),
          ),
        if (event.status == 'PUBLISHED' && _canOpen(onlineUrl))
          ActionButton(
            label: 'Открыть ссылку события',
            action: () => _open(onlineUrl!),
          ),
      ],
    );
  }
}

bool _canOpen(Uri? uri) =>
    uri != null &&
    uri.host.isNotEmpty &&
    (uri.scheme == 'https' || uri.scheme == 'http');

Future<void> _open(Uri uri) async {
  if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    throw const FormatException('Не удалось открыть ссылку.');
  }
}
