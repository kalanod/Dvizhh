import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/app_text_field.dart';
import '../../../design_system/async_content.dart';
import '../../auth/presentation/session_provider.dart';
import '../../profile/presentation/friends_providers.dart';
import '../../profile/presentation/user_preview_tile.dart';
import '../domain/event.dart';
import '../domain/event_roster.dart';
import 'event_editor_providers.dart';
import 'event_participant_list.dart';
import 'event_providers.dart';

final _rosterProvider = Provider.autoDispose.family((ref, Event event) {
  final viewer = ref.watch(sessionProvider.select((s) => s.value?.id));
  final friends = viewer == null
      ? null
      : ref.watch(friendsProvider(viewer)).value;
  return ref
      .watch(eventParticipantsProvider(event.id))
      .whenData(
        (people) => EventRoster(
          organizers: event.organizers,
          people: people,
          friendIds: {
            if (friends != null)
              for (final friend in friends) friend.id,
          },
          canReview: event.isOrganizer(viewer),
        ),
      );
});

class EventParticipantsTile extends ConsumerWidget {
  const EventParticipantsTile({super.key, required this.event});
  final Event event;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roster = ref.watch(_rosterProvider(event)).value;
    final total = roster?.confirmed.length ?? event.participantsCount;
    return UserPreviewTile(
      title: 'Участники',
      people: roster?.confirmed ?? const [],
      total: total,
      caption: roster?.caption ?? EventRoster.participantCount(total),
      trailing: event.capacity == null ? null : '$total / ${event.capacity}',
      onTap: () => context.pushNamed(
        'eventParticipants',
        pathParameters: {'id': event.id},
      ),
    );
  }
}

class EventParticipantsScreen extends ConsumerStatefulWidget {
  const EventParticipantsScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<EventParticipantsScreen> createState() =>
      _EventParticipantsScreenState();
}

class _EventParticipantsScreenState
    extends ConsumerState<EventParticipantsScreen> {
  final search = TextEditingController();
  String query = '';
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.id;
    final account = ref.watch(sessionProvider).value;
    final detail = ref.watch(eventDetailProvider(id));
    final event = detail.value;
    final manage =
        account != null &&
        event != null &&
        event.isOrganizer(account.id) &&
        event.status == 'PUBLISHED';
    return Scaffold(
      appBar: AppBar(title: const Text('Участники')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: AppTextField(
                    controller: search,
                    label: 'Имя или @ник',
                    labelMode: AppFieldLabel.placeholder,
                    autocorrect: false,
                    textInputAction: TextInputAction.search,
                    onChanged: (input) => setState(() => query = input),
                    onSubmitted: (_) => FocusScope.of(context).unfocus(),
                    suffixIcon: query.isEmpty
                        ? const Icon(Icons.search_rounded)
                        : IconButton(
                            tooltip: 'Очистить поиск',
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () {
                              search.clear();
                              setState(() => query = '');
                            },
                          ),
                  ),
                ),
                if (manage)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        onPressed: () => context.pushNamed(
                          'sendInvites',
                          pathParameters: {'id': id},
                        ),
                        icon: const Icon(Icons.person_add_alt_1_rounded),
                        label: const Text('Пригласить участника'),
                      ),
                    ),
                  ),
                Expanded(
                  child: AsyncContent(
                    value: detail,
                    retry: () => ref.invalidate(eventDetailProvider(id)),
                    builder: (value) => AsyncContent(
                      value: ref.watch(_rosterProvider(value)),
                      retry: () =>
                          ref.invalidate(eventParticipantsProvider(id)),
                      builder: (roster) => EventParticipantList(
                        roster: roster,
                        query: query,
                        onReview: account == null
                            ? null
                            : (userId, action) async {
                                await ref
                                    .read(eventEditorProvider)
                                    .manageParticipant(
                                      id,
                                      userId,
                                      account.id,
                                      action,
                                    );
                                if (!mounted) return;
                                refreshEventEditorData(ref, id, account.id);
                                ref.invalidate(eventParticipantsProvider(id));
                                await ref.read(
                                  eventParticipantsProvider(id).future,
                                );
                              },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
