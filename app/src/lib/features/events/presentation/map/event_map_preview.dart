import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/event.dart';
import '../event_card.dart';
import '../event_providers.dart';
import '../event_time.dart';

class EventMapPreview extends ConsumerWidget {
  const EventMapPreview({
    super.key,
    required this.eventId,
    required this.title,
    this.initialEvent,
    required this.onClose,
  });

  final String eventId, title;
  final Event? initialEvent;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(eventDetailProvider(eventId));
    final event = detail.asData?.value ?? initialEvent;
    final theme = Theme.of(context);
    final place = event?.place?.label;
    Widget image = ColoredBox(
      color: theme.colorScheme.primaryContainer,
      child: Icon(
        Icons.place_rounded,
        color: theme.colorScheme.onPrimaryContainer,
      ),
    );
    if (event?.coverUrl case final cover?) {
      image = EventCover(url: cover, height: 72);
    }

    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainer,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (detail.isLoading) const LinearProgressIndicator(minHeight: 2),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 6, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox.square(dimension: 72, child: image),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        event?.title ?? title,
                        style: theme.textTheme.titleMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (event != null)
                        Text(
                          eventDateLabel(context, event),
                          style: theme.textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (place != null && place.isNotEmpty)
                        Text(
                          place,
                          style: theme.textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Закрыть карточку',
                  onPressed: onClose,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.tonal(
                onPressed: () =>
                    context.pushNamed('event', pathParameters: {'id': eventId}),
                child: const Text('Открыть событие'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
