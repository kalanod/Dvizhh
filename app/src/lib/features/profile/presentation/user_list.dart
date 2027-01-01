import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/async_content.dart';
import '../domain/profile.dart';
import 'profile_avatar.dart';

enum UserBadge { friend, organizer }

class UserListAction {
  const UserListAction(
    this.label,
    this.onPressed, {
    this.icon,
    this.primary = false,
    this.pinned = false,
  });
  final String label;
  final Future<void> Function()? onPressed;
  final IconData? icon;
  final bool primary;

  /// Keep this action beside the overflow menu when more than two are offered.
  final bool pinned;
}

class UserListEntry {
  const UserListEntry(
    this.profile, {
    this.badges = const {},
    this.actions = const [],
  });
  final Profile profile;
  final Set<UserBadge> badges;
  final List<UserListAction> actions;
}

class UserList extends StatelessWidget {
  const UserList({
    super.key,
    required this.sections,
    required this.emptyText,
    this.footer,
  });
  final List<UserListSection> sections;
  final String emptyText;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final visible = sections.where((section) => section.count > 0);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            ...visible,
            if (footer != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: footer,
                ),
              ),
            if (visible.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      emptyText,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ),
              )
            else
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }
}

class UserListSection extends StatelessWidget {
  const UserListSection({
    super.key,
    required this.title,
    required this.count,
    required this.entryAt,
    this.highlighted = false,
    this.showCount = true,
    this.collapsed = false,
    this.onToggle,
  });
  final String title;
  final int count;
  final UserListEntry Function(int index) entryAt;
  final bool highlighted, showCount, collapsed;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Semantics(
                header: true,
                child: InkWell(
                  onTap: onToggle,
                  child: Row(
                    spacing: 8,
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (showCount)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: !highlighted
                                ? colors.surfaceContainerHighest
                                : colors.primaryContainer,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            child: Text(
                              '$count',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: !highlighted
                                    ? colors.onSurfaceVariant
                                    : colors.onPrimaryContainer,
                              ),
                            ),
                          ),
                        ),
                      if (onToggle != null)
                        Icon(
                          collapsed
                              ? Icons.expand_more_rounded
                              : Icons.expand_less_rounded,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (!collapsed)
            DecoratedSliver(
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(22),
              ),
              sliver: SliverList.separated(
                itemCount: count,
                separatorBuilder: (_, _) => Divider(
                  height: 1,
                  indent: 66,
                  endIndent: 14,
                  color: colors.outlineVariant,
                ),
                itemBuilder: (context, index) {
                  final entry = entryAt(index);
                  return _UserRow(
                    key: ValueKey(entry.profile.id),
                    entry: entry,
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _UserRow extends StatelessWidget {
  const _UserRow({super.key, required this.entry});
  final UserListEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profile = entry.profile;
    final host = entry.badges.contains(UserBadge.organizer);
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.only(start: 12, end: 8),
        horizontalTitleGap: 12,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        onTap: () => context.pushNamed(
          'userProfile',
          pathParameters: {'id': profile.id},
        ),
        leading: Stack(
          clipBehavior: Clip.none,
          children: [
            ProfileAvatar(profile: profile, size: 42),
            if (entry.badges.contains(UserBadge.friend))
              Positioned(
                right: -3,
                bottom: -2,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xff168357),
                    border: Border.all(
                      width: 2,
                      color: theme.colorScheme.surfaceContainer,
                    ),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.all(2),
                    child: Icon(
                      Icons.person_rounded,
                      size: 13,
                      color: Colors.white,
                      semanticLabel: 'Друг',
                    ),
                  ),
                ),
              ),
          ],
        ),
        title: Text(
          profile.displayName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall,
        ),
        subtitle: Text(
          '@${profile.username}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: !host && entry.actions.isEmpty
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (host)
                    const Icon(
                      Icons.star_rounded,
                      color: Color(0xffe6aa20),
                      size: 26,
                      semanticLabel: 'Организатор',
                    ),
                  if (entry.actions.isNotEmpty)
                    _Actions(actions: entry.actions),
                ],
              ),
      ),
    );
  }
}

class _Actions extends StatefulWidget {
  const _Actions({required this.actions});
  final List<UserListAction> actions;

  @override
  State<_Actions> createState() => _ActionsState();
}

class _ActionsState extends State<_Actions> {
  bool _busy = false;

  Future<void> _submit(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _button(UserListAction action) {
    final run = action.onPressed;
    final press = run == null ? null : () => _submit(run);
    final icon = action.icon;
    if (icon == null) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 132),
        child: FilledButton(
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          onPressed: press,
          child: Text(
            action.label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
    }
    return action.primary
        ? IconButton.filled(
            tooltip: action.label,
            onPressed: press,
            icon: Icon(icon),
          )
        : IconButton(tooltip: action.label, onPressed: press, icon: Icon(icon));
  }

  @override
  Widget build(BuildContext context) {
    final actions = widget.actions;
    if (_busy) {
      return const SizedBox.square(
        dimension: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    if (actions.length == 1) return _button(actions.single);
    if (actions.length == 2 && actions.every((item) => item.icon != null)) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: actions.map(_button).toList(),
      );
    }
    // Keep the name readable when a row has more than two controls.
    final pinned = actions
        .where((action) => action.pinned && action.icon != null)
        .firstOrNull;
    final menu = PopupMenuButton<UserListAction>(
      tooltip: 'Действия',
      onSelected: (action) {
        if (mounted && action.onPressed != null) _submit(action.onPressed!);
      },
      itemBuilder: (_) => [
        for (final action in actions)
          if (action != pinned)
            PopupMenuItem(
              value: action,
              enabled: action.onPressed != null,
              child: Text(action.label),
            ),
      ],
    );
    return pinned == null
        ? menu
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [_button(pinned), menu],
          );
  }
}
