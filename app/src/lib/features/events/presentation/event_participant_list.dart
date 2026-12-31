import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/async_content.dart';
import '../../profile/presentation/profile_avatar.dart';
import '../../profile/domain/profile.dart';
import '../domain/event_roster.dart';

typedef ReviewParticipant = Future<void> Function(String userId, bool accept);

class EventParticipantList extends StatelessWidget {
  const EventParticipantList({
    super.key,
    required this.roster,
    required this.query,
    this.onReview,
  });
  final EventRoster roster;
  final String query;
  final ReviewParticipant? onReview;

  @override
  Widget build(BuildContext context) {
    final requests = EventRoster.search(roster.requests, query);
    final staff = EventRoster.search(roster.staff, query);
    final going = EventRoster.search(roster.going, query);
    if (requests.isEmpty && staff.isEmpty && going.isEmpty) {
      return Center(
        child: Text(
          query.trim().isEmpty ? 'Пока нет участников' : 'Никого не нашли',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      );
    }
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        if (requests.isNotEmpty)
          _Section(
            title: 'Заявки',
            people: requests,
            roster: roster,
            onReview: onReview,
          ),
        if (staff.isNotEmpty)
          _Section(
            title: staff.length == 1 ? 'Организатор' : 'Организаторы',
            people: staff,
            roster: roster,
          ),
        if (going.isNotEmpty)
          _Section(title: 'Идут', people: going, roster: roster),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.people,
    required this.roster,
    this.onReview,
  });
  final String title;
  final List<Profile> people;
  final EventRoster roster;
  final ReviewParticipant? onReview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final review = onReview;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Semantics(
                header: true,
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
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: review == null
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
                          '${people.length}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: review == null
                                ? colors.onSurfaceVariant
                                : colors.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          DecoratedSliver(
            decoration: BoxDecoration(
              color: colors.surfaceContainer,
              borderRadius: BorderRadius.circular(22),
            ),
            sliver: SliverList.separated(
              itemCount: people.length,
              separatorBuilder: (_, _) => Divider(
                height: 1,
                indent: 66,
                endIndent: 14,
                color: colors.outlineVariant,
              ),
              itemBuilder: (context, index) {
                final person = people[index];
                return _ParticipantRow(
                  key: ValueKey(person.id),
                  profile: person,
                  isFriend: roster.friendIds.contains(person.id),
                  isHost: roster.organizerIds.contains(person.id),
                  review: review,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ParticipantRow extends StatelessWidget {
  const _ParticipantRow({
    super.key,
    required this.profile,
    required this.isFriend,
    required this.isHost,
    required this.review,
  });
  final Profile profile;
  final bool isHost, isFriend;
  final ReviewParticipant? review;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final action = review;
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
            if (isFriend)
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
        trailing: action == null
            ? isHost
                  ? const Icon(
                      Icons.star_rounded,
                      color: Color(0xffe6aa20),
                      size: 26,
                      semanticLabel: 'Организатор',
                    )
                  : null
            : _ReviewButtons(onReview: (accept) => action(profile.id, accept)),
      ),
    );
  }
}

class _ReviewButtons extends StatefulWidget {
  const _ReviewButtons({required this.onReview});
  final Future<void> Function(bool accept) onReview;

  @override
  State<_ReviewButtons> createState() => _ReviewButtonsState();
}

class _ReviewButtonsState extends State<_ReviewButtons> {
  bool _busy = false;

  Future<void> _submit(bool accept) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onReview(accept);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _busy
      ? const SizedBox(
          width: 96,
          child: Center(
            child: SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        )
      : Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Отклонить заявку',
              icon: const Icon(Icons.close_rounded),
              onPressed: () => _submit(false),
            ),
            IconButton.filled(
              tooltip: 'Принять заявку',
              icon: const Icon(Icons.check_rounded),
              onPressed: () => _submit(true),
            ),
          ],
        );
}
