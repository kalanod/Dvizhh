import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/app_date.dart';
import '../../../design_system/tab_swipe.dart';
import '../../events/presentation/address_locality.dart';
import '../../events/presentation/event_card.dart';
import '../domain/calendar_schedule.dart';
import 'calendar_grid.dart';

String _clock(BuildContext context, DateTime value) => MaterialLocalizations.of(
  context,
).formatTimeOfDay(TimeOfDay.fromDateTime(value), alwaysUse24HourFormat: true);

class AgendaTile extends ConsumerWidget {
  const AgendaTile({super.key, required this.entry, required this.day});
  final CalendarEntry entry;
  final DateTime day;

  String _time(BuildContext context) {
    final end = entry.end;
    if (entry.event.allDay) return 'Весь день';
    if (entry.first != day) {
      if (end != null && calendarDay(end) == day) {
        return 'До ${_clock(context, end)}';
      }
      return 'Весь день';
    }
    final start = _clock(context, entry.start);
    if (end == null) return start;
    if (calendarDay(end) != day) return 'С $start';
    return '$start – ${_clock(context, end)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final event = entry.event;
    final theme = Theme.of(context);
    final color = calendarColor(context, entry);
    final place = event.format == 'ONLINE'
        ? 'Онлайн'
        : displayAddress(ref, event.place);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: calendarMotion(context),
      curve: Curves.easeOutCubic,
      builder: (_, value, child) => Transform.translate(
        offset: Offset(0, 10 * (1 - value)),
        child: child,
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TabSwipeBoundary(
          child: Material(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(22),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () =>
                  context.pushNamed('event', pathParameters: {'id': event.id}),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  spacing: 14,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          Row(
                            spacing: 7,
                            children: [
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: color,
                                  shape: BoxShape.circle,
                                ),
                                child: const SizedBox.square(dimension: 9),
                              ),
                              Flexible(
                                child: Text(
                                  _time(context),
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            event.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (place != null && place.isNotEmpty)
                            Text(
                              place,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (event.coverUrl case final cover?)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: SizedBox.square(
                          dimension: 72,
                          child: EventCover(url: cover, height: 72),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AgendaSuggestion extends StatelessWidget {
  const AgendaSuggestion({
    super.key,
    required this.empty,
    required this.next,
    required this.onTap,
  });
  final CalendarEntry? next;
  final bool empty;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final upcoming = next;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (empty)
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 22),
            child: Column(
              spacing: 8,
              children: [
                Icon(Icons.wb_sunny_outlined, size: 32, color: colors.primary),
                Text('День свободен', style: theme.textTheme.titleMedium),
                Text(
                  'Здесь появятся события, на которые вы записались.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        TabSwipeBoundary(
          child: upcoming == null
              ? FilledButton.tonalIcon(
                  onPressed: onTap,
                  icon: const Icon(Icons.explore_outlined),
                  label: const Text('Открыть афишу'),
                )
              : Material(
                  color: colors.primaryContainer.withValues(alpha: .58),
                  borderRadius: BorderRadius.circular(22),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: const ValueKey('calendar-next-event'),
                    onTap: onTap,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        spacing: 10,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 5,
                              children: [
                                Text(
                                  'Дальше · ${appReadableDate(context, upcoming.first)}',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: colors.onPrimaryContainer,
                                  ),
                                ),
                                Text(
                                  upcoming.event.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall,
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.arrow_forward_rounded,
                            color: colors.onPrimaryContainer,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
