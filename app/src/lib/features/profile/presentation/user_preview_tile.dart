import 'package:material_ui/material_ui.dart';

import '../domain/profile.dart';
import 'profile_avatar.dart';

/// Callers supply profiles in priority order, optionally just the first page.
class UserPreviewTile extends StatelessWidget {
  const UserPreviewTile({
    super.key,
    required this.title,
    required this.people,
    required this.total,
    required this.caption,
    required this.onTap,
    this.trailing,
  });

  final String title;
  final List<Profile> people;
  final int total;
  final String caption;
  final String? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 12, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(title, style: theme.textTheme.titleMedium),
                  ),
                  if (trailing case final label?)
                    Text(label, style: theme.textTheme.labelLarge),
                  const SizedBox(width: 6),
                  const Icon(Icons.chevron_right_rounded, size: 22),
                ],
              ),
              Wrap(
                spacing: 14,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (people.isNotEmpty)
                    ExcludeSemantics(
                      child: _AvatarStack(people: people, total: total),
                    ),
                  Text(
                    caption,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AvatarStack extends StatelessWidget {
  const _AvatarStack({required this.people, required this.total});
  final List<Profile> people;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final visible = people.take(3).toList(growable: false);
    final remaining = total - visible.length;
    const step = 28.0;
    final circles = <Widget>[
      for (final profile in visible) ProfileAvatar(profile: profile, size: 36),
      if (remaining > 0)
        CircleAvatar(
          radius: 18,
          backgroundColor: colors.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '+$remaining',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.onSecondaryContainer,
                ),
              ),
            ),
          ),
        ),
    ];
    return SizedBox(
      height: 40,
      width: 40 + step * (circles.length - 1),
      child: Stack(
        children: [
          for (int i = 0; i < circles.length; i++)
            Positioned(
              left: i * step,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.surface,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: circles[i],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
