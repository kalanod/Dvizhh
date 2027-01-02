import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/action_button.dart';
import '../../../design_system/async_content.dart';
import '../domain/friends_repository.dart';
import 'friends_providers.dart';

enum FriendshipAction {
  request('Добавить в друзья', Icons.person_add_alt_1_rounded),
  accept('Принять в друзья', Icons.check_rounded),
  decline('Отклонить', Icons.close_rounded),
  cancel('Отменить заявку', Icons.close_rounded),
  remove('Удалить из друзей', Icons.person_remove_outlined);

  const FriendshipAction(this.label, this.icon);
  final String label;
  final IconData icon;

  static List<FriendshipAction> available(
    Friendship? relationship,
    String viewer,
  ) => switch (relationship) {
    (status: 'PENDING', :final senderId) when senderId == viewer => const [
      cancel,
    ],
    (status: 'PENDING', senderId: _) => const [decline, accept],
    (status: 'ACCEPTED', senderId: _) => const [remove],
    _ => const [request],
  };

  Future<void> run(WidgetRef ref, String viewer, String other) async {
    final context = ref.context;
    if (this == remove) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Удалить из друзей?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Удалить'),
            ),
          ],
        ),
      );
      if (!context.mounted || confirmed != true) return;
    }
    final repository = ref.read(friendsRepositoryProvider);
    switch (this) {
      case request:
        await repository.request(viewer, other);
      case accept || decline:
        await repository.respond(viewer, other, this == accept);
      case cancel || remove:
        await repository.remove(viewer, other);
    }
    if (context.mounted) refreshFriends(ref, viewer, other);
  }
}

class FriendshipActions extends ConsumerWidget {
  const FriendshipActions({
    super.key,
    required this.viewer,
    required this.other,
  });
  final String viewer, other;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = friendshipProvider((id: viewer, other: other));
    return AsyncContent(
      value: ref.watch(provider),
      retry: () => ref.invalidate(provider),
      builder: (relationship) {
        final actions = FriendshipAction.available(relationship, viewer);
        return Wrap(
          spacing: 8,
          children: [
            for (final action in actions)
              ActionButton(
                key: ValueKey(action.name),
                label: action.label,
                action: () => action.run(ref, viewer, other),
              ),
          ],
        );
      },
    );
  }
}
