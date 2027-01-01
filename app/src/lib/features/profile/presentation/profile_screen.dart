import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/async_content.dart';
import '../../../design_system/tab_swipe.dart';
import '../../auth/presentation/session_provider.dart';
import '../domain/profile.dart';
import 'friends_providers.dart';
import 'friendship_actions.dart';
import 'profile_avatar.dart';
import 'profile_providers.dart';
import 'user_preview_tile.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key, this.id});
  final String? id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Профиль'),
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        actionsPadding: const EdgeInsetsDirectional.only(end: 12),
        actions: [
          if (id == null) ...[
            TabSwipeBoundary(
              child: IconButton.filledTonal(
                tooltip: 'Уведомления',
                onPressed: () => context.pushNamed('inbox'),
                icon: const Icon(Icons.notifications_none_rounded),
              ),
            ),
            TabSwipeBoundary(
              child: IconButton.filledTonal(
                tooltip: 'Настройки',
                onPressed: () => context.pushNamed('settings'),
                icon: const Icon(Icons.settings_outlined),
              ),
            ),
          ],
        ],
      ),
      body: AsyncContent(
        value: session,
        retry: () => ref.invalidate(sessionProvider),
        builder: (account) {
          final profileId = id ?? account?.id;
          if (profileId == null) return const SizedBox.shrink();
          final provider = profileProvider(profileId);
          return AsyncContent(
            value: ref.watch(provider),
            retry: () => ref.invalidate(provider),
            builder: (profile) => _ProfileContent(
              profile: profile,
              viewerId: account?.id,
              onRefresh: () async {
                if (profileId == account?.id) {
                  ref.invalidate(friendPreviewProvider(profileId));
                }
                await ref
                    .refresh(provider.future)
                    .then<void>((_) {}, onError: (Object _) {});
              },
            ),
          );
        },
      ),
    );
  }
}

class _FriendsPreview extends ConsumerWidget {
  const _FriendsPreview({required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = ref.watch(friendPreviewProvider(id)).value;
    final total = preview?.total ?? 0;
    final word = switch (total % 100) {
      >= 11 && <= 14 => 'друзей',
      _ => switch (total % 10) {
        1 => 'друг',
        >= 2 && <= 4 => 'друга',
        _ => 'друзей',
      },
    };
    return UserPreviewTile(
      title: 'Друзья',
      people: preview?.people ?? const [],
      total: total,
      caption: preview == null
          ? 'Открыть список'
          : total == 0
          ? 'Пока нет друзей'
          : '$total $word',
      onTap: () => context.pushNamed('friends'),
    );
  }
}

class _ProfileContent extends StatelessWidget {
  const _ProfileContent({
    required this.profile,
    required this.viewerId,
    required this.onRefresh,
  });

  final Profile profile;
  final String? viewerId;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final ownsProfile = viewerId == profile.id;
    final bio = profile.bio?.trim();
    final theme = Theme.of(context);

    return SafeArea(
      top: false,
      child: RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    _ProfileHeader(
                      profile: profile,
                      onEdit: ownsProfile
                          ? () => context.pushNamed('editProfile')
                          : null,
                    ),
                    if (viewerId != null && !ownsProfile)
                      FriendshipActions(viewer: viewerId!, other: profile.id),
                    if (bio != null && bio.isNotEmpty)
                      _ProfilePanel(
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 8,
                            children: [
                              Text(
                                'О себе',
                                style: theme.textTheme.titleMedium,
                              ),
                              Text(
                                bio,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (ownsProfile)
                      TabSwipeBoundary(child: _FriendsPreview(id: profile.id)),
                    if (profile.createdAt case final createdAt?)
                      _ProfileAge(createdAt: createdAt),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String profileAgeLabel(DateTime createdAt, DateTime now) {
  DateTime day(DateTime date) => DateTime.utc(date.year, date.month, date.day);
  final elapsed = day(now.toLocal())
      .difference(day(createdAt.toLocal()))
      .inDays;
  final days = elapsed < 0 ? 1 : elapsed + 1;
  final unit = switch (days % 100) {
    >= 11 && <= 14 => 'дней',
    _ => switch (days % 10) {
      1 => 'день',
      >= 2 && <= 4 => 'дня',
      _ => 'дней',
    },
  };
  return 'На движ уже $days $unit';
}

final _todayProvider = Provider.autoDispose((ref) {
  final now = DateTime.now();
  final midnight = DateTime(now.year, now.month, now.day + 1);
  final timer = Timer(midnight.difference(now), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return now;
});

class _ProfileAge extends ConsumerWidget {
  const _ProfileAge({required this.createdAt});
  final DateTime createdAt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 6,
        children: [
          Flexible(
            child: Text(
              profileAgeLabel(createdAt, ref.watch(_todayProvider)),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const Icon(
            Icons.favorite_rounded,
            color: Color(0xffed526e),
            size: 18,
          ),
        ],
      ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.profile, this.onEdit});

  final Profile profile;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final city = profile.city?.trim();
    final accent = colors.primary.withValues(alpha: .18);
    return _ProfilePanel(
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: AlignmentDirectional.topEnd,
                  end: AlignmentDirectional.bottomStart,
                  colors: [colors.primaryContainer, colors.surfaceContainer],
                ),
              ),
            ),
          ),
          PositionedDirectional(
            top: -110,
            end: -72,
            child: IgnorePointer(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  for (final diameter in [284.0, 236.0, 188.0])
                    Container(
                      width: diameter,
                      height: diameter,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: accent),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          width: 2,
                          color: Theme.of(context).colorScheme.surface,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: ProfileAvatar(profile: profile, size: 80),
                      ),
                    ),
                    if (onEdit != null)
                      TabSwipeBoundary(
                        child: IconButton.filledTonal(
                          tooltip: 'Редактировать профиль',
                          onPressed: onEdit,
                          icon: const Icon(Icons.edit_outlined),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Semantics(
                  header: true,
                  child: Text(
                    profile.displayName,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '@${profile.username}',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (city != null && city.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surface.withValues(alpha: .75),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            size: 17,
                            color: colors.primary,
                          ),
                          Flexible(
                            child: Text(
                              city,
                              style: theme.textTheme.labelLarge,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfilePanel extends StatelessWidget {
  const _ProfilePanel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: child,
    );
  }
}
