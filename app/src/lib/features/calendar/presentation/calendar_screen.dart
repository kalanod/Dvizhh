import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/app_date.dart';
import '../../../design_system/app_segmented_control.dart';
import '../../../design_system/async_content.dart';
import '../../../design_system/tab_swipe.dart';
import '../../auth/presentation/session_provider.dart';
import '../domain/calendar_schedule.dart';
import 'calendar_agenda.dart';
import 'calendar_grid.dart';
import 'calendar_providers.dart';

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});
  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  DateTime today = calendarDay(DateTime.now());
  late DateTime selected = today;
  bool month = false;
  Timer? _midnight;
  final _scroll = ScrollController();
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _syncToday);
    _syncToday();
  }

  void _syncToday() {
    final now = DateTime.now();
    final current = calendarDay(now);
    if (current != today) {
      setState(() {
        if (selected == today) selected = current;
        today = current;
      });
    }
    _midnight?.cancel();
    _midnight = Timer(
      DateTime(now.year, now.month, now.day + 1).difference(now),
      _syncToday,
    );
  }

  @override
  void dispose() {
    _midnight?.cancel();
    _scroll.dispose();
    _lifecycle.dispose();
    super.dispose();
  }

  void _jumpToDay(DateTime date) {
    select(date);
    if (!_scroll.hasClients || _scroll.offset == 0) return;
    final duration = calendarMotion(context);
    if (duration == Duration.zero) {
      _scroll.jumpTo(0);
    } else {
      _scroll.animateTo(0, duration: duration, curve: Curves.easeOutCubic);
    }
  }

  void select(DateTime date) {
    if (date != selected) setState(() => selected = date);
  }

  @override
  Widget build(BuildContext context) {
    final viewer = ref.watch(
      sessionProvider.select((session) => session.value?.id),
    );
    if (viewer == null) return const SizedBox.shrink();
    final provider = calendarScheduleProvider(viewer);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Календарь'),
        backgroundColor: theme.scaffoldBackgroundColor,
        actionsPadding: const EdgeInsets.only(right: 14),
        actions: [
          TabSwipeBoundary(
            child: TextButton.icon(
              onPressed: () => _jumpToDay(today),
              icon: const Icon(Icons.today_rounded, size: 19),
              label: const Text('Сегодня'),
            ),
          ),
        ],
      ),
      body: AsyncContent(
        value: ref.watch(provider),
        retry: () => ref.invalidate(calendarProvider(viewer)),
        builder: (schedule) {
          final entries = schedule.on(selected);
          final next = schedule.after(selected);
          final dayLabel = selected == today
              ? 'Сегодня'
              : selected == today.add(const Duration(days: 1))
              ? 'Завтра'
              : selected == today.subtract(const Duration(days: 1))
              ? 'Вчера'
              : null;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: RefreshIndicator(
                onRefresh: () => ref
                    .refresh(calendarProvider(viewer).future)
                    .then<void>((_) {}, onError: (Object _) {}),
                child: ListView.builder(
                  controller: _scroll,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                  itemCount:
                      2 +
                      entries.length +
                      (next != null || entries.isEmpty ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return TabSwipeBoundary(
                        child: Column(
                          spacing: 12,
                          children: [
                            AppSegmentedControl<bool>(
                              options: const {false: 'Неделя', true: 'Месяц'},
                              value: month,
                              onChanged: (value) =>
                                  setState(() => month = value),
                            ),
                            CalendarGrid(
                              schedule: schedule,
                              selected: selected,
                              today: today,
                              month: month,
                              onSelected: select,
                            ),
                          ],
                        ),
                      );
                    }
                    if (index == 1) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(4, 22, 4, 12),
                        child: AnimatedSwitcher(
                          duration: calendarMotion(context),
                          child: Row(
                            key: ValueKey(selected),
                            children: [
                              Expanded(
                                child: Text(
                                  [
                                    ?dayLabel,
                                    appReadableDate(
                                      context,
                                      selected,
                                      today: today,
                                    ),
                                  ].join(' · '),
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (entries.isNotEmpty)
                                Badge.count(
                                  count: entries.length,
                                  backgroundColor:
                                      theme.colorScheme.primaryContainer,
                                  textColor:
                                      theme.colorScheme.onPrimaryContainer,
                                ),
                            ],
                          ),
                        ),
                      );
                    }
                    if (index < entries.length + 2) {
                      final entry = entries[index - 2];
                      return AgendaTile(
                        key: ValueKey((selected, entry.event.occurrenceId)),
                        entry: entry,
                        day: selected,
                      );
                    }
                    return AgendaSuggestion(
                      key: ValueKey(selected),
                      empty: entries.isEmpty,
                      next: next,
                      onTap: next == null
                          ? () => context.go('/')
                          : () => _jumpToDay(next.first),
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
