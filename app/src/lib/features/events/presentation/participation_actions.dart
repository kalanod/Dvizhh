import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../design_system/action_button.dart';
import '../../auth/presentation/session_provider.dart';
import '../../calendar/presentation/calendar_providers.dart';
import '../../my_events/domain/my_events_repository.dart';
import '../../my_events/presentation/my_events_providers.dart';
import '../../notifications/presentation/inbox_providers.dart';
import '../domain/event.dart';
import '../domain/participation.dart';
import 'event_editor_providers.dart';
import 'event_providers.dart';

class ParticipationActions extends ConsumerWidget {
  const ParticipationActions({super.key, required this.event});
  final Event event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewer = ref.watch(
      sessionProvider.select((session) => session.value?.id),
    );
    final status = event.participationStatus;
    final type = event.participationType;
    final option = ref.watch(participationTypesProvider).asData?.value[type];
    final label = switch (status) {
      ParticipationStatus.going => 'Участие подтверждено',
      ParticipationStatus.requested => 'Заявка на рассмотрении',
      ParticipationStatus.invited => 'Вас пригласили',
      ParticipationStatus.rejected => 'Заявка отклонена',
      ParticipationStatus.attended => 'Вы посетили событие',
      ParticipationStatus.noShow => 'Вы не пришли',
      _ => null,
    };
    final onlineUrl = Uri.tryParse(event.onlineUrl ?? '');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (option != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Tooltip(
              message: option.description,
              triggerMode: TooltipTriggerMode.tap,
              showDuration: const Duration(seconds: 5),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  option.name,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            ),
          ),
        if (label != null)
          Text(
            label,
            style: status == ParticipationStatus.rejected
                ? TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontWeight: FontWeight.w600,
                  )
                : null,
          ),
        if (viewer != null &&
            viewer != event.organizerId &&
            event.availableActions.isNotEmpty)
          ParticipationButtons(event: event),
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

/// Both the invitation inbox and event page use the actions authorized by the API.
class ParticipationButtons extends ConsumerStatefulWidget {
  const ParticipationButtons({super.key, required this.event});
  final Event event;

  @override
  ConsumerState<ParticipationButtons> createState() =>
      _ParticipationButtonsState();
}

class _ParticipationButtonsState extends ConsumerState<ParticipationButtons> {
  bool _busy = false;

  Future<void> _run(ParticipationAction action) async {
    final viewer = ref.read(sessionProvider).value;
    if (_busy || viewer == null) return;
    final event = widget.event;
    setState(() => _busy = true);
    try {
      switch (action) {
        case ParticipationAction.leave || ParticipationAction.withdraw:
          await ref.read(eventRepositoryProvider).leave(event.id, viewer.id);
        case ParticipationAction.join || ParticipationAction.request:
          await ref.read(eventRepositoryProvider).join(event.id, viewer.id);
        case ParticipationAction.acceptInvitation ||
            ParticipationAction.declineInvitation:
          final invitation = event.invitationId;
          if (invitation == null) {
            throw const FormatException('Приглашение недоступно.');
          }
          await ref
              .read(inboxRepositoryProvider)
              .respond(
                invitation,
                viewer.id,
                action == ParticipationAction.acceptInvitation,
              );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        // Reconcile stale actions when an organizer changed the roster meanwhile.
        ref.invalidate(eventDetailProvider(event.id));
        ref.invalidate(eventParticipantsProvider(event.id));
        ref.invalidate(calendarProvider(viewer.id));
        if (event.invitationId != null) ref.invalidate(incomingInvitesProvider);
        for (final list in [
          PersonalEventList.participating,
          PersonalEventList.requested,
        ]) {
          ref.invalidate(
            personalEventsProvider((userId: viewer.id, list: list)),
          );
        }
        ref.read(eventFeedProvider.notifier).reload();
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      for (final action in widget.event.availableActions)
        ActionButton(
          key: ValueKey(action),
          label: switch (action) {
            ParticipationAction.join => 'Участвовать',
            ParticipationAction.request => 'Подать заявку',
            ParticipationAction.leave => 'Отменить участие',
            ParticipationAction.withdraw => 'Отозвать заявку',
            ParticipationAction.acceptInvitation => 'Принять приглашение',
            ParticipationAction.declineInvitation => 'Отклонить приглашение',
          },
          action: _busy ? null : () => _run(action),
        ),
    ],
  );
}
