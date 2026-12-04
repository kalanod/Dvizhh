import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/action_button.dart';
import '../../../design_system/async_content.dart';
import 'friends_providers.dart';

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
    Future<void> change(String action) async {
      final repository = ref.read(friendsRepositoryProvider);
      switch (action) {
        case 'request':
          await repository.request(viewer, other);
        case 'accept' || 'decline':
          await repository.respond(viewer, other, action == 'accept');
        default:
          await repository.remove(viewer, other);
      }
      if (context.mounted) refreshFriends(ref, viewer, other);
    }

    return AsyncContent(
      value: ref.watch(provider),
      retry: () => ref.invalidate(provider),
      builder: (relationship) {
        final actions = switch (relationship) {
          (status: 'PENDING', :final senderId) when senderId == viewer => [
            ('Отменить заявку', 'remove'),
          ],
          (status: 'PENDING', senderId: _) => [
            ('Принять в друзья', 'accept'),
            ('Отклонить', 'decline'),
          ],
          (status: 'ACCEPTED', senderId: _) => [
            ('Удалить из друзей', 'remove'),
          ],
          _ => [('Добавить в друзья', 'request')],
        };
        return Wrap(
          spacing: 8,
          children: [
            for (final (label, action) in actions)
              ActionButton(
                key: ValueKey(action),
                label: label,
                action: () => change(action),
              ),
          ],
        );
      },
    );
  }
}
