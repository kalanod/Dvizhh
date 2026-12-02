import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/action_button.dart';
import '../../../design_system/async_content.dart';
import '../../auth/presentation/auth_screen.dart';
import '../../auth/presentation/session_provider.dart';
import '../../events/presentation/event_card.dart';
import '../domain/my_events_repository.dart';
import 'my_events_providers.dart';

class MyEventsScreen extends ConsumerStatefulWidget {
  const MyEventsScreen({super.key});

  @override
  ConsumerState<MyEventsScreen> createState() => _MyEventsScreenState();
}

class _MyEventsScreenState extends ConsumerState<MyEventsScreen> {
  PersonalEventList _list = PersonalEventList.favorites;
  static const _choices = [
    PersonalEventList.favorites,
    PersonalEventList.participating,
    PersonalEventList.requested,
    PersonalEventList.organized,
    PersonalEventList.drafts,
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Мои события')),
    floatingActionButton: ref.watch(sessionProvider).value == null
        ? null
        : FloatingActionButton(
            tooltip: 'Создать событие',
            onPressed: () => context.pushNamed('createEvent'),
            child: const Icon(Icons.add),
          ),
    body: AsyncContent(
      value: ref.watch(sessionProvider),
      retry: () => ref.invalidate(sessionProvider),
      builder: (account) => account == null
          ? const LoginPrompt(message: 'Войдите, чтобы увидеть свои события.')
          : Column(
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    spacing: 8,
                    children: [
                      for (final type in _choices)
                        ChoiceChip(
                          label: Text(type.label),
                          selected: _list == type,
                          onSelected: (_) => setState(() => _list = type),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: PersonalList(
                    key: ValueKey((account.id, _list)),
                    listKey: (userId: account.id, list: _list),
                  ),
                ),
              ],
            ),
    ),
  );
}

class PersonalList extends ConsumerStatefulWidget {
  const PersonalList({super.key, required this.listKey});
  final PersonalListKey listKey;

  @override
  ConsumerState<PersonalList> createState() => _PersonalListState();
}

class _PersonalListState extends ConsumerState<PersonalList> {
  bool _more = true;

  @override
  Widget build(BuildContext context) {
    final provider = personalEventsProvider(widget.listKey);
    return AsyncContent(
      value: ref.watch(provider),
      retry: () => ref.invalidate(provider),
      builder: (events) => RefreshIndicator(
        onRefresh: () async {
          setState(() => _more = true);
          await ref
              .refresh(provider.future)
              .then<void>((_) {}, onError: (Object _) {});
        },
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          itemCount: events.isEmpty
              ? 1
              : events.length +
                    (_more && events.length >= PersonalEvents.pageSize ? 1 : 0),
          itemBuilder: (context, index) {
            if (events.isEmpty) return const Text('Здесь пока нет событий.');
            if (index < events.length) return EventCard(event: events[index]);
            return ActionButton(
              label: 'Показать ещё',
              action: () async {
                final more = await ref.read(provider.notifier).loadMore();
                if (mounted) setState(() => _more = more);
              },
            );
          },
        ),
      ),
    );
  }
}
