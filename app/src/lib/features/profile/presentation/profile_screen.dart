import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_providers.dart';
import '../../../design_system/action_button.dart';
import '../../../design_system/async_content.dart';
import '../../../design_system/tab_swipe.dart';
import '../../auth/presentation/auth_screen.dart';
import '../../auth/presentation/session_provider.dart';
import '../data/api_profile_repository.dart';
import '../domain/profile.dart';
import 'friendship_actions.dart';
import 'profile_avatar.dart';

final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  return ApiProfileRepository(ref.watch(apiClientProvider));
});

final profileProvider = FutureProvider.autoDispose.family((ref, String id) {
  return ref.watch(profileRepositoryProvider).get(id);
});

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
          if (id == null)
            TabSwipeBoundary(
              child: IconButton.filledTonal(
                tooltip: 'Уведомления',
                onPressed: () => context.pushNamed('inbox'),
                icon: const Icon(Icons.notifications_none_rounded),
              ),
            ),
        ],
      ),
      body: AsyncContent(
        value: session,
        retry: () => ref.invalidate(sessionProvider),
        builder: (account) {
          final profileId = id ?? account?.id;
          if (profileId == null) {
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: const _ProfilePanel(
                    child: LoginPrompt(
                      message: 'Войдите, чтобы открыть профиль.',
                    ),
                  ),
                ),
              ),
            );
          }
          final provider = profileProvider(profileId);
          return AsyncContent(
            value: ref.watch(provider),
            retry: () => ref.invalidate(provider),
            builder: (profile) => _ProfileContent(
              profile: profile,
              viewerId: account?.id,
              onRefresh: () => ref
                  .refresh(provider.future)
                  .then<void>(
                    (_) {},
                    onError: (
                      Object _,
                    ) {}, // AsyncContent shows the refresh error.
                  ),
              onLogout: ref.read(sessionProvider.notifier).logout,
            ),
          );
        },
      ),
    );
  }
}

class _ProfileContent extends StatelessWidget {
  const _ProfileContent({
    required this.profile,
    required this.viewerId,
    required this.onRefresh,
    required this.onLogout,
  });

  final Profile profile;
  final String? viewerId;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onLogout;

  @override
  Widget build(BuildContext context) {
    final ownsProfile = viewerId == profile.id;
    final bio = profile.bio?.trim();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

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
                    if (ownsProfile) ...[
                      TabSwipeBoundary(
                        child: _ProfilePanel(
                          child: ListTile(
                            minTileHeight: 68,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                            ),
                            leading: DecoratedBox(
                              decoration: BoxDecoration(
                                color: colors.secondaryContainer,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: SizedBox.square(
                                dimension: 42,
                                child: Icon(
                                  Icons.people_outline_rounded,
                                  color: colors.onSecondaryContainer,
                                ),
                              ),
                            ),
                            title: Text(
                              'Друзья',
                              style: theme.textTheme.titleMedium,
                            ),
                            trailing: Icon(
                              Icons.chevron_right_rounded,
                              color: colors.onSurfaceVariant,
                            ),
                            onTap: () => context.pushNamed('friends'),
                          ),
                        ),
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TabSwipeBoundary(
                          child: FilledButtonTheme(
                            data: FilledButtonThemeData(
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                foregroundColor: colors.error,
                              ),
                            ),
                            child: ActionButton(
                              label: 'Выйти',
                              action: onLogout,
                            ),
                          ),
                        ),
                      ),
                    ],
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
