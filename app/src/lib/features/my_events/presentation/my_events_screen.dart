import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/action_button.dart';
import '../../../design_system/app_segmented_control.dart';
import '../../../design_system/async_content.dart';
import '../../../design_system/tab_swipe.dart';
import '../../auth/presentation/auth_screen.dart';
import '../../auth/presentation/session_provider.dart';
import '../../events/presentation/event_card.dart';
import '../domain/my_events_repository.dart';
import 'my_events_providers.dart';

const _pageInset = 12.0;

class MyEventsScreen extends ConsumerWidget {
  const MyEventsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('Мои события')),
    floatingActionButton: ref.watch(sessionProvider).value == null
        ? null
        : TabSwipeBoundary(
            child: FloatingActionButton(
              tooltip: 'Создать событие',
              onPressed: () => context.pushNamed('createEvent'),
              child: const Icon(Icons.add),
            ),
          ),
    body: AsyncContent(
      value: ref.watch(sessionProvider),
      retry: () => ref.invalidate(sessionProvider),
      builder: (account) {
        if (account == null) {
          return const LoginPrompt(
            message: 'Войдите, чтобы увидеть свои события.',
          );
        }
        final preference = ref.watch(defaultPersonalTabProvider(account.id));
        if (preference.isLoading && !preference.hasValue) {
          return const Center(child: CircularProgressIndicator());
        }
        return _PersonalEventTabs(
          key: ValueKey(account.id),
          userId: account.id,
          initialList: preference.value ?? PersonalEventList.favorites,
          saveDefault: (list) => ref
              .read(personalTabPreferenceStoreProvider)
              .write(account.id, list),
        );
      },
    ),
  );
}

class _PersonalEventTabs extends StatefulWidget {
  const _PersonalEventTabs({
    super.key,
    required this.userId,
    required this.initialList,
    required this.saveDefault,
  });

  final String userId;
  final PersonalEventList initialList;
  final Future<void> Function(PersonalEventList) saveDefault;

  @override
  State<_PersonalEventTabs> createState() => _PersonalEventTabsState();
}

class _PersonalEventTabsState extends State<_PersonalEventTabs>
    with SingleTickerProviderStateMixin {
  static const _lists = PersonalEventList.values;
  static final _labels = {for (final list in _lists) list: list.label};
  late final _tabs = TabController(
    length: _lists.length,
    vsync: this,
    initialIndex: widget.initialList.index,
  );
  late final _tabChanges = Listenable.merge([_tabs, _tabs.animation]);

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  bool _savingDefault = false;

  Future<void> _showTabMenu(PersonalEventList list, BuildContext anchor) async {
    if (_savingDefault) return;
    final box = anchor.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final bottomLeft = box.localToGlobal(
      box.size.bottomLeft(Offset.zero),
      ancestor: overlay,
    );
    final position = RelativeRect.fromRect(
      bottomLeft.translate(0, 4) & Size(box.size.width, 0),
      Offset.zero & overlay.size,
    );
    final shouldSave = await showMenu<bool>(
      context: context,
      position: position,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      items: const [
        PopupMenuItem(value: true, child: Text('Открывать по умолчанию')),
      ],
    );
    if (shouldSave != true || !mounted || _savingDefault) return;

    _savingDefault = true;
    try {
      await widget.saveDefault(list);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('По умолчанию будет открываться «${list.label}»'),
          ),
        );
      }
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(error))));
      }
    } finally {
      _savingDefault = false;
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListenableBuilder(
        listenable: _tabChanges,
        builder: (context, _) => TabSwipeBoundary(
          child: AppSegmentedControl<PersonalEventList>(
            options: _labels,
            scrollable: true,
            scrollPadding: const EdgeInsets.symmetric(horizontal: _pageInset),
            value: _lists[_tabs.index],
            onLongPress: _showTabMenu,
            position: _tabs.indexIsChanging || _tabs.offset == 0
                ? null
                : _tabs.animation!.value,
            onChanged: (list) => _tabs.animateTo(
              list.index,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : null,
            ),
          ),
        ),
      ),
      Expanded(
        child: TabSwipeBoundary(
          child: TabBarView(
            controller: _tabs,
            children: [
              for (final list in _lists)
                PersonalList(
                  key: ValueKey(list),
                  listKey: (userId: widget.userId, list: list),
                ),
            ],
          ),
        ),
      ),
    ],
  );
}

class PersonalList extends ConsumerStatefulWidget {
  const PersonalList({super.key, required this.listKey});
  final PersonalListKey listKey;

  @override
  ConsumerState<PersonalList> createState() => _PersonalListState();
}

class _PersonalListState extends ConsumerState<PersonalList>
    with AutomaticKeepAliveClientMixin<PersonalList> {
  bool _more = true;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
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
          padding: const EdgeInsets.all(_pageInset),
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
