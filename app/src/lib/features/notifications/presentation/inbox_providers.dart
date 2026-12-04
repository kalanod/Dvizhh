import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_providers.dart';
import '../../../design_system/page_controls.dart';
import '../data/api_inbox_repository.dart';
import '../domain/inbox_repository.dart';

final inboxRepositoryProvider = Provider<InboxRepository>((ref) {
  return ApiInboxRepository(ref.watch(apiClientProvider));
});

typedef InboxPage = ({String userId, int offset});

final notificationsProvider = FutureProvider.autoDispose.family((
  ref,
  InboxPage page,
) {
  return ref
      .watch(inboxRepositoryProvider)
      .notifications(page.userId, offset: page.offset, limit: listPageSize);
});

final incomingInvitesProvider = FutureProvider.autoDispose.family((
  ref,
  InboxPage page,
) {
  return ref
      .watch(inboxRepositoryProvider)
      .incoming(page.userId, offset: page.offset, limit: listPageSize);
});

final sentInvitesProvider = FutureProvider.autoDispose.family((
  ref,
  ({String id, String actorId, int offset}) page,
) {
  return ref
      .watch(inboxRepositoryProvider)
      .sent(page.id, page.actorId, offset: page.offset, limit: listPageSize);
});
