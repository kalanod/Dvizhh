import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/config/app_config.dart';
import '../../../design_system/action_button.dart';
import '../../auth/presentation/session_provider.dart';
import '../../calendar/presentation/calendar_screen.dart';
import '../../my_events/domain/my_events_repository.dart';
import '../../my_events/presentation/my_events_providers.dart';
import '../../notifications/presentation/inbox_providers.dart';
import '../domain/event.dart';
import 'event_providers.dart';

class ParticipationActions extends ConsumerWidget {
  const ParticipationActions({super.key, required this.event});
  final Event event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(sessionProvider).value;
    final status = event.participationStatus;
    final byInvitation = event.visibility == 'UNLISTED';
    final canLeave = status == 'GOING' || status == 'REQUESTED';
    final canConfirmRequest = byInvitation && status == 'REQUESTED';
    final label = switch (status) {
      'GOING' => 'Участие подтверждено',
      'REQUESTED' when !byInvitation => 'Заявка на рассмотрении',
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

    Future<void> changeParticipation({required bool leave}) async {
      var viewer = ref.read(sessionProvider).value;
      if (viewer == null) {
        final signedIn = await context.pushNamed<bool>('login');
        if (!context.mounted || signedIn != true) return;
        viewer = ref.read(sessionProvider).value;
      }
      if (viewer == null || viewer.id == event.organizerId) return;
      final repository = ref.read(eventRepositoryProvider);
      if (leave) {
        await repository.leave(event.id, viewer.id);
      } else {
        await repository.join(event.id, viewer.id);
      }
      if (!context.mounted) return;
      if (byInvitation) {
        ref.read(eventFeedProvider.notifier).reload();
        if (!leave) ref.invalidate(incomingInvitesProvider);
      }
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
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          spacing: 10,
          children: [
            Icon(
              Icons.people_outline_rounded,
              size: 19,
              color: Theme.of(context).colorScheme.primary,
            ),
            Expanded(
              child: Text(
                'Участников: ${event.participantsCount}${event.capacity == null ? '' : ' / ${event.capacity}'}',
              ),
            ),
          ],
        ),
        if (byInvitation) const Text('По приглашению'),
        if (label != null) Text(label),
        if (displayJoin && canConfirmRequest)
          ActionButton(
            label: 'Участвовать',
            action: () => changeParticipation(leave: false),
          ),
        if (displayJoin && (canLeave || canJoin))
          ActionButton(
            key: const ValueKey('participation'),
            label: canLeave
                ? (status == 'GOING' ? 'Отменить участие' : 'Отозвать заявку')
                : (event.joinPolicy == 'REQUEST'
                      ? 'Подать заявку'
                      : 'Участвовать'),
            action: () => changeParticipation(leave: canLeave),
          ),
        if (byInvitation && event.status == 'PUBLISHED')
          ActionButton(
            label: 'Скопировать ссылку-приглашение',
            action: () async {
              final link = ref
                  .read(appConfigProvider)
                  .origin
                  .replace(pathSegments: ['events', event.id]);
              await Clipboard.setData(ClipboardData(text: link.toString()));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Ссылка скопирована')),
              );
            },
          ),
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
