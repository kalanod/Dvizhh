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
        actions: [
          if (id == null)
            TabSwipeBoundary(
              child: IconButton(
                tooltip: 'Уведомления',
                onPressed: () => context.pushNamed('inbox'),
                icon: const Icon(Icons.notifications_none),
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
            return const LoginPrompt(
              message: 'Войдите, чтобы открыть профиль.',
            );
          }
          return AsyncContent(
            value: ref.watch(profileProvider(profileId)),
            retry: () => ref.invalidate(profileProvider(profileId)),
            builder: (profile) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (profile.avatarUrl case final url?) _Avatar(url: url),
                Text(
                  profile.displayName,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                Text('@${profile.username}'),
                if (profile.city case final city?) Text(city),
                if (profile.bio case final bio?) Text(bio),
                if (profileId == account?.id)
                  TabSwipeBoundary(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextButton(
                          onPressed: () => context.pushNamed('editProfile'),
                          child: const Text('Редактировать профиль'),
                        ),
                        TextButton(
                          onPressed: () => context.pushNamed('friends'),
                          child: const Text('Друзья'),
                        ),
                        ActionButton(
                          label: 'Выйти',
                          action: ref.read(sessionProvider.notifier).logout,
                        ),
                      ],
                    ),
                  )
                else if (account != null)
                  FriendshipActions(viewer: account.id, other: profileId),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Avatar extends ConsumerWidget {
  const _Avatar({required this.url});
  final String url;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final image = ref.watch(apiImageProvider(url));
    final bytes = image.isLoading ? null : image.asData?.value;
    return Align(
      alignment: Alignment.centerLeft,
      child: ClipOval(
        child: SizedBox.square(
          dimension: 72,
          child: bytes == null
              ? const Icon(Icons.person_outline)
              : Image.memory(
                  bytes,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const Icon(Icons.person_outline),
                ),
        ),
      ),
    );
  }
}
