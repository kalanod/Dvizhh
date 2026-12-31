import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/action_button.dart';
import '../../auth/presentation/session_provider.dart';
import '../domain/event.dart';
import 'event_editor_providers.dart';

class EventOrganizer extends ConsumerWidget {
  const EventOrganizer({super.key, required this.event});
  final Event event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(sessionProvider).value;
    if (account == null || account.id != event.organizerId) {
      return const SizedBox.shrink();
    }
    if (event.status != 'PUBLISHED') return const SizedBox.shrink();
    return ActionButton(
      label: 'Отменить событие',
      action: () async {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Отменить событие?'),
            content: const Text('Участники получат уведомление об отмене.'),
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
    );
  }
}
