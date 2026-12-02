import 'package:material_ui/material_ui.dart';

import '../../../../design_system/async_content.dart';
import '../../domain/event.dart';
import '../../domain/event_repository.dart';
import '../event_providers.dart';
import '../event_time.dart';

class EventMapList extends StatelessWidget {
  const EventMapList({
    super.key,
    required this.state,
    required this.groups,
    required this.onGroup,
    required this.onEvent,
    required this.onMore,
    required this.onRetry,
    this.onCloseGroup,
    this.error,
    this.loading = false,
    this.emptyMessage = 'В этой области нет событий',
  });

  final FeedState? state;
  final List<EventMarker> groups;
  final ValueChanged<EventMarker> onGroup;
  final ValueChanged<Event> onEvent;
  final VoidCallback onMore, onRetry;
  final VoidCallback? onCloseGroup;
  final Object? error;
  final bool loading;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    final events = state?.page.events ?? const <Event>[];
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      sliver: SliverMainAxisGroup(
        slivers: [
          if (onCloseGroup != null)
            SliverToBoxAdapter(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: onCloseGroup,
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Все события в области'),
                ),
              ),
            ),
          if (loading)
            const SliverToBoxAdapter(
              child: LinearProgressIndicator(minHeight: 2),
            )
          else if (error != null)
            SliverToBoxAdapter(
              child: ListTile(
                title: Text(errorMessage(error!)),
                trailing: IconButton(
                  tooltip: 'Повторить',
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                ),
              ),
            )
          else if (groups.isEmpty && events.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(emptyMessage),
              ),
            ),
          SliverList.builder(
            itemCount: groups.length + events.length,
            itemBuilder: (context, index) {
              if (index < groups.length) {
                final group = groups[index];
                return _MapListRow(
                  key: ValueKey(group.id),
                  title: group.title ?? 'Группа событий',
                  subtitle: 'Событий: ${group.count}',
                  icon: Icons.layers_outlined,
                  onTap: () => onGroup(group),
                );
              }
              final event = events[index - groups.length];
              return _MapListRow(
                key: ValueKey(event.occurrenceId),
                title: event.title,
                subtitle: eventDateLabel(context, event),
                icon: Icons.place_outlined,
                onTap: () => onEvent(event),
              );
            },
          ),
          if (state?.pageError case final error?)
            SliverToBoxAdapter(child: Text(errorMessage(error))),
          if (!loading && state?.page.nextCursor != null)
            SliverToBoxAdapter(
              child: TextButton(
                onPressed: state!.loadingMore ? null : onMore,
                child: Text(state!.loadingMore ? 'Загрузка…' : 'Показать ещё'),
              ),
            ),
        ],
      ),
    );
  }
}

class _MapListRow extends StatelessWidget {
  const _MapListRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  final String title, subtitle;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(17),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          leading: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(9),
              child: Icon(icon, size: 19, color: colors.onPrimaryContainer),
            ),
          ),
          title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right, size: 20),
          onTap: onTap,
        ),
      ),
    );
  }
}
