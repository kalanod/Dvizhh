import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/app_segmented_control.dart';
import '../../../design_system/async_content.dart';
import '../../../design_system/page_controls.dart';
import '../../auth/presentation/auth_screen.dart';
import '../../auth/presentation/session_provider.dart';
import 'friends_providers.dart';
import 'friendship_actions.dart';

enum _FriendsSection { friends, incoming, outgoing }

class FriendsScreen extends ConsumerWidget {
  const FriendsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('Друзья')),
    body: AsyncContent(
      value: ref.watch(sessionProvider),
      retry: () => ref.invalidate(sessionProvider),
      builder: (account) => account == null
          ? const LoginPrompt(message: 'Войдите, чтобы увидеть друзей.')
          : _Friends(key: ValueKey(account.id), id: account.id),
    ),
  );
}

class _Friends extends ConsumerStatefulWidget {
  const _Friends({super.key, required this.id});
  final String id;

  @override
  ConsumerState<_Friends> createState() => _FriendsState();
}

class _FriendsState extends ConsumerState<_Friends> {
  _FriendsSection _section = _FriendsSection.friends;
  int _offset = 0;

  void _open(String id) =>
      context.pushNamed('userProfile', pathParameters: {'id': id});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: AppSegmentedControl<_FriendsSection>(
          options: const {
            _FriendsSection.friends: 'Друзья',
            _FriendsSection.incoming: 'Входящие',
            _FriendsSection.outgoing: 'Исходящие',
          },
          value: _section,
          onChanged: (value) => setState(() {
            _section = value;
            _offset = 0;
          }),
        ),
      ),
      Expanded(
        child: _section == _FriendsSection.friends ? _accepted() : _requests(),
      ),
    ],
  );

  Widget _accepted() {
    final provider = friendsProvider(widget.id);
    return AsyncContent(
      value: ref.watch(provider),
      retry: () => ref.invalidate(provider),
      builder: (friends) => ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (friends.isEmpty)
            const Text(
              'Список друзей пуст. Можно добавить человека из его профиля.',
            ),
          for (final friend in friends)
            ListTile(
              title: Text(friend.displayName),
              subtitle: Text('@${friend.username}'),
              onTap: () => _open(friend.id),
            ),
        ],
      ),
    );
  }

  Widget _requests() {
    final provider = friendRequestsProvider((
      id: widget.id,
      incoming: _section == _FriendsSection.incoming,
      offset: _offset,
    ));
    return AsyncContent(
      value: ref.watch(provider),
      retry: () => ref.invalidate(provider),
      builder: (requests) => ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (requests.isEmpty) const Text('Заявок пока нет.'),
          for (final request in requests)
            Card(
              child: ListTile(
                title: Text(request.profile.displayName),
                onTap: () => _open(request.profile.id),
                subtitle: FriendshipActions(
                  viewer: widget.id,
                  other: request.profile.id,
                ),
              ),
            ),
          if (_offset > 0 || requests.length >= listPageSize)
            PageControls(
              offset: _offset,
              count: requests.length,
              onChanged: (value) => setState(() => _offset = value),
            ),
        ],
      ),
    );
  }
}
