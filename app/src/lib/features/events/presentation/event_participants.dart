import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/app_text_field.dart';
import '../../../design_system/async_content.dart';
import '../../auth/presentation/session_provider.dart';
import '../../profile/presentation/friends_providers.dart';
import '../../profile/presentation/profile_avatar.dart';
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
          canReview: event.isOrganizer(viewer) && event.status == 'PUBLISHED',
        ),
      );
});

class EventParticipantsTile extends ConsumerWidget {
  const EventParticipantsTile({super.key, required this.event});
  final Event event;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final state = ref.watch(_rosterProvider(event));
    final roster = state.value;
    final avatars = roster?.preview ?? [];
    final caption =
        roster?.caption ??
        EventRoster.participantCount(event.participantsCount);
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.pushNamed(
          'eventParticipants',
          pathParameters: {'id': event.id},
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 12, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Участники',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (event.capacity case final capacity?)
                    Text(
                      '${roster?.going.length ?? event.participantsCount} / $capacity',
                      style: theme.textTheme.labelLarge,
                    ),
                  const SizedBox(width: 6),
                  const Icon(Icons.chevron_right_rounded, size: 22),
                ],
              ),
              Wrap(
                spacing: 14,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (avatars.isNotEmpty)
                    SizedBox(
                      height: 40,
                      width: 40 + 26.0 * (avatars.length - 1),
                      child: Stack(
                        children: [
                          for (int i = avatars.length - 1; i >= 0; i--)
                            Positioned(
                              left: i * 26.0,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: theme.colorScheme.surface,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: ProfileAvatar(
                                    profile: avatars[i],
                                    size: 36,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Text(
                    caption,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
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
                        onReview: !manage
                            ? null
                            : (userId, accept) async {
                                await ref
                                    .read(eventEditorProvider)
                                    .review(id, userId, account.id, accept);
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
