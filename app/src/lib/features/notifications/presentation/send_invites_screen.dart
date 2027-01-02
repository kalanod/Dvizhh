import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/action_button.dart';
import '../../../design_system/app_segmented_control.dart';
import '../../../design_system/app_field_frame.dart';
import '../../../design_system/app_text_field.dart';
import '../../../design_system/async_content.dart';
import '../../../design_system/page_controls.dart';
import '../../auth/presentation/session_provider.dart';
import '../../events/presentation/event_providers.dart';
import '../../events/presentation/event_editor_providers.dart';
import '../../events/domain/participation.dart';
import '../../profile/presentation/friends_providers.dart';
import '../../profile/presentation/user_list.dart';
import 'inbox_providers.dart';

class SendInvitesScreen extends ConsumerWidget {
  const SendInvitesScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('Приглашения на событие')),
    body: AsyncContent(
      value: ref.watch(eventDetailProvider(id)),
      retry: () => ref.invalidate(eventDetailProvider(id)),
      builder: (event) {
        final account = ref.watch(sessionProvider).value;
        if (account == null ||
            !event.isOrganizer(account.id) ||
            event.status != 'PUBLISHED') {
          return const Center(
            child: Text('Приглашения для этого события недоступны.'),
          );
        }
        return _InviteForm(
          key: ValueKey((account.id, id)),
          id: id,
          actorId: account.id,
        );
      },
    ),
  );
}

class _InviteForm extends ConsumerStatefulWidget {
  const _InviteForm({super.key, required this.id, required this.actorId});
  final String id, actorId;

  @override
  ConsumerState<_InviteForm> createState() => _InviteFormState();
}

class _InviteFormState extends ConsumerState<_InviteForm> {
  final _search = TextEditingController();
  String _query = '';
  int _offset = 0;
  bool _sent = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _page(int value) => setState(() => _offset = value);

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: AppSegmentedControl<bool>(
          options: const {false: 'Пригласить друга', true: 'Отправленные'},
          value: _sent,
          onChanged: (value) => setState(() {
            _sent = value;
            _offset = 0;
          }),
        ),
      ),
      if (!_sent)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, AppFieldFrame.spacing),
          child: AppTextField(
            controller: _search,
            maxLength: 120,
            textInputAction: TextInputAction.search,
            label: 'Имя или никнейм',
            labelMode: AppFieldLabel.placeholder,
            suffixIcon: IconButton(
              tooltip: 'Найти друга',
              onPressed: _apply,
              icon: const Icon(Icons.search),
            ),
            onSubmitted: (_) => _apply(),
          ),
        ),
      Expanded(child: _sent ? _sentList() : _friendList()),
    ],
  );

  void _apply() => setState(() {
    _query = _search.text.trim();
    _offset = 0;
  });

  Widget _friendList() {
    final roster = eventParticipantsProvider(widget.id);
    return AsyncContent(
      value: ref.watch(roster),
      retry: () => ref.invalidate(roster),
      builder: (people) => _friends({
        for (final person in people) person.profile.id: person.status,
      }),
    );
  }

  Widget _friends(Map<String, ParticipationStatus> roster) {
    final provider = friendSearchProvider((
      id: widget.actorId,
      query: _query,
      offset: _offset,
    ));
    return AsyncContent(
      value: ref.watch(provider),
      retry: () => ref.invalidate(provider),
      builder: (friends) => UserList(
        key: ValueKey((_query, _offset)),
        emptyText: 'Подходящих друзей нет.',
        sections: [
          UserListSection(
            title: 'Друзья',
            count: friends.length,
            showCount: false,
            entryAt: (index) {
              final friend = friends[index];
              final status = switch (roster[friend.id]) {
                ParticipationStatus.invited => 'Отправлено',
                ParticipationStatus.requested => 'Есть заявка',
                ParticipationStatus.going => 'Участвует',
                ParticipationStatus.rejected => 'Отклонено',
                ParticipationStatus.attended => 'Посетил',
                ParticipationStatus.noShow => 'Не пришёл',
                ParticipationStatus.cancelled || null => null,
              };
              return UserListEntry(
                friend,
                badges: const {UserBadge.friend},
                actions: [
                  UserListAction(
                    status ?? 'Пригласить',
                    status != null
                        ? null
                        : () async {
                            await ref
                                .read(inboxRepositoryProvider)
                                .invite(widget.id, widget.actorId, friend.id);
                            if (!mounted) return;
                            ref.invalidate(sentInvitesProvider);
                            ref.invalidate(
                              eventParticipantsProvider(widget.id),
                            );
                          },
                  ),
                ],
              );
            },
          ),
        ],
        footer: _offset > 0 || friends.length >= listPageSize
            ? PageControls(
                offset: _offset,
                count: friends.length,
                onChanged: _page,
              )
            : null,
      ),
    );
  }

  Widget _sentList() {
    final provider = sentInvitesProvider((
      id: widget.id,
      actorId: widget.actorId,
      offset: _offset,
    ));
    return AsyncContent(
      value: ref.watch(provider),
      retry: () => ref.invalidate(provider),
      builder: (invitations) => ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (invitations.isEmpty) const Text('Приглашений пока нет.'),
          for (final invitation in invitations)
            ListTile(
              title: Text(invitation.inviteeName ?? 'Получатель'),
              subtitle: Text(switch (invitation.status) {
                'PENDING' => 'Ожидает ответа',
                'ACCEPTED' => 'Принято',
                'DECLINED' => 'Отклонено',
                'REVOKED' => 'Отозвано',
                _ => 'Закрыто',
              }),
              trailing: invitation.status == 'PENDING'
                  ? ActionButton(
                      label: 'Отозвать',
                      action: () async {
                        await ref
                            .read(inboxRepositoryProvider)
                            .revoke(invitation.id, widget.actorId);
                        if (!mounted) return;
                        ref.invalidate(provider);
                        ref.invalidate(eventParticipantsProvider(widget.id));
                      },
                    )
                  : null,
            ),
          if (_offset > 0 || invitations.length >= listPageSize)
            PageControls(
              offset: _offset,
              count: invitations.length,
              onChanged: _page,
            ),
        ],
      ),
    );
  }
}
