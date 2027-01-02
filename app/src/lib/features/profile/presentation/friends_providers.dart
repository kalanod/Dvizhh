import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_providers.dart';
import '../../../design_system/page_controls.dart';
import '../data/api_friends_repository.dart';
import '../domain/friends_repository.dart';

final friendsRepositoryProvider = Provider<FriendsRepository>((ref) {
  return ApiFriendsRepository(ref.watch(apiClientProvider));
});

final friendPreviewProvider = FutureProvider.autoDispose.family((
  ref,
  String id,
) {
  return ref.watch(friendsRepositoryProvider).preview(id);
});

final friendsProvider = FutureProvider.autoDispose.family((ref, String id) {
  return ref.watch(friendsRepositoryProvider).list(id);
});

typedef FriendsSearch = ({String id, String query, int offset});

final friendSearchProvider = FutureProvider.autoDispose.family((
  ref,
  FriendsSearch key,
) {
  return ref
      .watch(friendsRepositoryProvider)
      .search(key.id, key.query, offset: key.offset, limit: listPageSize);
});

typedef FriendshipKey = ({String id, String other});

final friendshipProvider = FutureProvider.autoDispose.family((
  ref,
  FriendshipKey key,
) {
  return ref.watch(friendsRepositoryProvider).relationship(key.id, key.other);
});

typedef FriendRequestPage = ({String id, bool incoming, int offset});

final friendRequestsProvider = FutureProvider.autoDispose.family((
  ref,
  FriendRequestPage key,
) {
  return ref
      .watch(friendsRepositoryProvider)
      .requests(
        key.id,
        incoming: key.incoming,
        offset: key.offset,
        limit: listPageSize,
      );
});

void refreshFriends(WidgetRef ref, String viewer, String other) {
  ref.invalidate(friendshipProvider((id: viewer, other: other)));
  ref.invalidate(friendsProvider(viewer));
  ref.invalidate(friendPreviewProvider(viewer));
  ref.invalidate(friendSearchProvider);
  ref.invalidate(friendRequestsProvider);
}
