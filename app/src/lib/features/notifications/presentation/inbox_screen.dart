import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/action_button.dart';
import '../../../design_system/app_segmented_control.dart';
import '../../../design_system/app_date.dart';
import '../../../design_system/async_content.dart';
import '../../../design_system/page_controls.dart';
import '../../auth/presentation/auth_screen.dart';
import '../../auth/presentation/session_provider.dart';
import '../../calendar/presentation/calendar_screen.dart';
import '../../events/presentation/event_providers.dart';
import '../../my_events/domain/my_events_repository.dart';
import '../../my_events/presentation/my_events_providers.dart';
import 'inbox_providers.dart';

class InboxScreen extends ConsumerWidget {
  const InboxScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('Уведомления')),
    body: AsyncContent(
      value: ref.watch(sessionProvider),
      retry: () => ref.invalidate(sessionProvider),
      builder: (account) => account == null
          ? const LoginPrompt(
              message: 'Войдите, чтобы увидеть уведомления и приглашения.',
            )
          : _Inbox(key: ValueKey(account.id), userId: account.id),
    ),
  );
}

class _Inbox extends ConsumerStatefulWidget {
  const _Inbox({super.key, required this.userId});
  final String userId;

  @override
  ConsumerState<_Inbox> createState() => _InboxState();
}

class _InboxState extends ConsumerState<_Inbox> {
  int _offset = 0;
  bool _invites = false;

  void _switch(bool invites) => setState(() {
    _invites = invites;
    _offset = 0;
  });
  void _page(int value) => setState(() => _offset = value);

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: AppSegmentedControl<bool>(
          options: const {false: 'События', true: 'Приглашения'},
          value: _invites,
          onChanged: _switch,
        ),
      ),
      Expanded(child: _invites ? _invitationList() : _notificationList()),
    ],
  );

  Widget _notificationList() {
    final provider = notificationsProvider((
      userId: widget.userId,
      offset: _offset,
    ));
    return AsyncContent(
      value: ref.watch(provider),
      retry: () => ref.invalidate(provider),
      builder: (items) => RefreshIndicator(
        onRefresh: () => ref
            .refresh(provider.future)
            .then<void>((_) {}, onError: (Object _) {}),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          children: [
            if (items.isEmpty) const Text('Уведомлений пока нет.'),
            for (final item in items)
              ListTile(
                leading: Icon(
                  item.read
                      ? Icons.notifications_none
                      : Icons.notifications_active_outlined,
                ),
                title: Text(item.title),
                subtitle: Text(
                  item.kind == 'EVENT_CANCELLED'
                      ? 'Событие отменено'
                      : 'Событие обновлено',
                ),
                trailing: Text(appCompactDate(item.createdAt.toLocal())),
                onTap: () async {
                  if (!item.read) {
                    try {
                      await ref
                          .read(inboxRepositoryProvider)
                          .read(widget.userId, item.id);
                      if (mounted) ref.invalidate(provider);
                    } catch (error) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(errorMessage(error))),
                        );
                      }
                    }
                  }
                  if (mounted) {
                    context.pushNamed(
                      'event',
                      pathParameters: {'id': item.eventId},
                    );
                  }
                },
              ),
            if (_offset > 0 || items.length >= listPageSize)
              PageControls(
                offset: _offset,
                count: items.length,
                onChanged: _page,
              ),
          ],
        ),
      ),
    );
  }

  Widget _invitationList() {
    final provider = incomingInvitesProvider((
      userId: widget.userId,
      offset: _offset,
    ));
    return AsyncContent(
      value: ref.watch(provider),
      retry: () => ref.invalidate(provider),
      builder: (items) => RefreshIndicator(
        onRefresh: () => ref
            .refresh(provider.future)
            .then<void>((_) {}, onError: (Object _) {}),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          children: [
            if (items.isEmpty) const Text('Приглашений пока нет.'),
            for (final item in items)
              Card(
                child: ListTile(
                  title: Text(item.event.title),
                  onTap: () => context.pushNamed(
                    'event',
                    pathParameters: {'id': item.event.id},
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (item.invitation.message case final message?)
                        Text(message),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final (label, accept) in [
                            ('Принять приглашение', true),
                            ('Отклонить', false),
                          ])
                            ActionButton(
                              label: label,
                              action: () async {
                                await ref
                                    .read(inboxRepositoryProvider)
                                    .respond(
                                      item.invitation.id,
                                      widget.userId,
                                      accept,
                                    );
                                if (!mounted) return;
                                if (accept &&
                                    item.event.visibility == 'UNLISTED') {
                                  ref.read(eventFeedProvider.notifier).reload();
                                }
                                ref.invalidate(provider);
                                ref.invalidate(
                                  eventDetailProvider(item.event.id),
                                );
                                ref.invalidate(calendarProvider(widget.userId));
                                ref.invalidate(
                                  personalEventsProvider((
                                    userId: widget.userId,
                                    list: PersonalEventList.participating,
                                  )),
                                );
                                ref.invalidate(
                                  personalEventsProvider((
                                    userId: widget.userId,
                                    list: PersonalEventList.requested,
                                  )),
                                );
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            if (_offset > 0 || items.length >= listPageSize)
              PageControls(
                offset: _offset,
                count: items.length,
                onChanged: _page,
              ),
          ],
        ),
      ),
    );
  }
}
