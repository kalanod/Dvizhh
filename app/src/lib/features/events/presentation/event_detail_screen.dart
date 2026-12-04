import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/action_button.dart';
import '../../../design_system/async_content.dart';
import '../../auth/presentation/session_provider.dart';
import '../domain/event.dart';
import 'event_hero_cover.dart';
import 'event_organizer.dart';
import 'event_preferences.dart';
import 'event_providers.dart';
import 'event_tag_category_label.dart' show eventCategoryColor;
import 'event_time.dart';
import 'participation_actions.dart';

class EventDetailScreen extends ConsumerWidget {
  const EventDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final event = ref.watch(eventDetailProvider(id));
    final viewerId = ref.watch(
      sessionProvider.select((session) => session.value?.id),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Событие')),
      body: AsyncContent(
        value: event,
        retry: () => ref.invalidate(eventDetailProvider(id)),
        builder: (value) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
              children: [
                _EventSummary(
                  event: value,
                  actions: [
                    if (viewerId != null &&
                        viewerId == value.organizerId &&
                        (value.status == 'DRAFT' ||
                            value.status == 'PUBLISHED'))
                      IconButton.filledTonal(
                        tooltip: value.status == 'DRAFT'
                            ? 'Открыть черновик'
                            : 'Редактировать событие',
                        onPressed: () => context.pushNamed(
                          'editEvent',
                          pathParameters: {'id': id},
                        ),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    Semantics(
                      selected: value.isFavorite,
                      child: ActionButton.icon(
                        key: const ValueKey('favorite'),
                        label: value.isFavorite
                            ? 'Убрать из избранного'
                            : 'В избранное',
                        icon: value.isFavorite
                            ? Icons.bookmark_rounded
                            : Icons.bookmark_border_rounded,
                        action: () => updateEventPreference(
                          context,
                          ref,
                          id,
                          EventPreference.favorite,
                          enabled: !value.isFavorite,
                        ),
                      ),
                    ),
                  ],
                ),
                if (value.description.trim().isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _EventSection(
                    title: 'О событии',
                    child: Text(
                      value.description,
                      style: Theme.of(context).textTheme.bodyLarge
                          ?.copyWith(height: 1.45),
                    ),
                  ),
                ],
                if (value.organizerId case final organizer?) ...[
                  const SizedBox(height: 12),
                  _EventSection(
                    title: 'Организатор',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const CircleAvatar(
                            child: Icon(Icons.person_outline),
                          ),
                          title: const Text('Профиль организатора'),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => context.pushNamed(
                            'userProfile',
                            pathParameters: {'id': organizer},
                          ),
                        ),
                        if (viewerId == organizer &&
                            value.status == 'PUBLISHED')
                          EventOrganizer(event: value),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EventSummary extends StatelessWidget {
  const _EventSummary({required this.event, required this.actions});
  final Event event;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final place = event.place?.label;
    final status = switch (event.status) {
      'DRAFT' => 'Черновик',
      'CANCELLED' => 'Событие отменено',
      _ => null,
    };
    final format = switch (event.format) {
      'ONLINE' => 'Онлайн',
      'HYBRID' => 'Очно и онлайн',
      _ => null,
    };

    return Material(
      color: colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EventHeroCover(coverUrl: event.coverUrl, actions: actions),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              spacing: 14,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _EventBadge(label: _priceLabel(event), emphasized: true),
                    if (status != null) _EventBadge(label: status),
                    if (format != null) _EventBadge(label: format),
                  ],
                ),
                Semantics(
                  header: true,
                  child: Text(
                    event.title,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    _EventFact(
                      icon: Icons.calendar_today_outlined,
                      text: eventDateLabel(context, event),
                    ),
                    if (place != null && place.isNotEmpty)
                      _EventFact(icon: Icons.place_outlined, text: place),
                  ],
                ),
                if (event.tags.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final group in groupEventTags(event.tags))
                        for (final tag in group.tags)
                          _EventBadge(
                            label: tag.label,
                            borderColor:
                                eventCategoryColor(tag.category?.color) ??
                                colors.outlineVariant,
                          ),
                    ],
                  ),
                const Divider(height: 1),
                ParticipationActions(event: event),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EventFact extends StatelessWidget {
  const _EventFact({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 10,
    children: [
      Icon(icon, size: 19, color: Theme.of(context).colorScheme.primary),
      Expanded(
        child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
      ),
    ],
  );
}

class _EventBadge extends StatelessWidget {
  const _EventBadge({
    required this.label,
    this.emphasized = false,
    this.borderColor,
  });
  final String label;
  final bool emphasized;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: emphasized ? colors.primaryContainer : colors.surfaceContainer,
        borderRadius: BorderRadius.circular(40),
        border: borderColor == null ? null : Border.all(color: borderColor!),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: emphasized
                ? colors.onPrimaryContainer
                : colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _EventSection extends StatelessWidget {
  const _EventSection({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Column(
          spacing: 6,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(title, style: theme.textTheme.titleMedium),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

String _priceLabel(Event event) =>
    event.priceType == 'FREE' ? 'Бесплатно' : event.price;
