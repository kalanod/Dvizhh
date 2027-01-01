import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../design_system/action_button.dart';
import '../../auth/presentation/session_provider.dart';
import '../../calendar/presentation/calendar_providers.dart';
import '../../my_events/domain/my_events_repository.dart';
import '../../my_events/presentation/my_events_providers.dart';
import '../domain/event.dart';
import '../domain/participation_type.dart';
import 'event_editor_providers.dart';
import 'event_providers.dart';

class ParticipationActions extends ConsumerWidget {
  const ParticipationActions({super.key, required this.event});
  final Event event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(sessionProvider).value;
    final status = event.participationStatus;
    final type = event.participationType;
    final option = ref.watch(participationTypesProvider).asData?.value[type];
    final canLeave = status == 'GOING' || status == 'REQUESTED';
    final label = switch (status) {
      'GOING' => 'Участие подтверждено',
      'REQUESTED' => 'Заявка на рассмотрении',
      'REJECTED' => 'Заявка отклонена',
      _ => null,
    };
    final canJoin = status != 'REJECTED';
    final onlineUrl = Uri.tryParse(event.onlineUrl ?? '');
    final displayJoin =
        event.status == 'PUBLISHED' && account?.id != event.organizerId;

    Future<void> changeParticipation({required bool leave}) async {
      final viewer = ref.read(sessionProvider).value;
      if (viewer == null || viewer.id == event.organizerId) return;
      final repository = ref.read(eventRepositoryProvider);
      if (leave) {
        await repository.leave(event.id, viewer.id);
      } else {
        await repository.join(event.id, viewer.id);
      }
      if (!context.mounted) return;
      ref.invalidate(eventDetailProvider(event.id));
      ref.invalidate(eventParticipantsProvider(event.id));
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
        if (label != null) Text(label),
        if (displayJoin && (canLeave || canJoin))
          ActionButton(
            key: const ValueKey('participation'),
            label: canLeave
                ? (status == 'GOING' ? 'Отменить участие' : 'Отозвать заявку')
                : (type == ParticipationType.request
                      ? 'Подать заявку'
                      : 'Участвовать'),
            action: () => changeParticipation(leave: canLeave),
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
