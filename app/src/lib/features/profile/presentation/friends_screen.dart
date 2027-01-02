import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/app_segmented_control.dart';
import '../../../design_system/async_content.dart';
import '../../../design_system/page_controls.dart';
import '../../auth/presentation/session_provider.dart';
import 'friends_providers.dart';
import 'friendship_actions.dart';
import 'user_list.dart';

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
          ? const SizedBox.shrink()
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

  UserListAction _action(FriendshipAction action, String other) =>
      UserListAction(
        action.label,
        () => action.run(ref, widget.id, other),
        icon: action.icon,
        primary: action == FriendshipAction.accept,
      );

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
      builder: (friends) => UserList(
        emptyText:
            'Список друзей пуст. Можно добавить человека из его профиля.',
        sections: [
          UserListSection(
            title: 'Мои друзья',
            count: friends.length,
            entryAt: (index) {
              final friend = friends[index];
              return UserListEntry(
                friend,
                badges: const {UserBadge.friend},
                actions: [_action(FriendshipAction.remove, friend.id)],
              );
            },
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
      builder: (requests) => UserList(
        key: ValueKey((_section, _offset)),
        emptyText: 'Заявок пока нет.',
        sections: [
          UserListSection(
            title: _section == _FriendsSection.incoming
                ? 'Входящие заявки'
                : 'Исходящие заявки',
            count: requests.length,
            showCount: false,
            entryAt: (index) {
              final request = requests[index];
              return UserListEntry(
                request.profile,
                actions: [
                  for (final action in FriendshipAction.available(
                    request.friendship,
                    widget.id,
                  ))
                    _action(action, request.profile.id),
                ],
              );
            },
          ),
        ],
        footer: _offset > 0 || requests.length >= listPageSize
            ? PageControls(
                offset: _offset,
                count: requests.length,
                onChanged: (value) => setState(() => _offset = value),
              )
            : null,
      ),
    );
  }
}
