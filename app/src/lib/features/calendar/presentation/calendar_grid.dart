import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';

import '../../events/presentation/event_tag_category_label.dart';
import '../domain/calendar_schedule.dart';

Duration calendarMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : const Duration(milliseconds: 230);

Color calendarColor(BuildContext context, CalendarEntry entry) =>
    eventCategoryColor(entry.event.tags.firstOrNull?.category?.color) ??
    Theme.of(context).colorScheme.primary;

const _months = [
  'Январь',
  'Февраль',
  'Март',
  'Апрель',
  'Май',
  'Июнь',
  'Июль',
  'Август',
  'Сентябрь',
  'Октябрь',
  'Ноябрь',
  'Декабрь',
];
const _weekdays = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];

DateTime _monday(DateTime date) =>
    date.subtract(Duration(days: date.weekday - 1));

class CalendarGrid extends StatefulWidget {
  const CalendarGrid({
    super.key,
    required this.schedule,
    required this.selected,
    required this.today,
    required this.onSelected,
  });
  final CalendarSchedule schedule;
  final DateTime selected, today;
  final ValueChanged<DateTime> onSelected;

  @override
  State<CalendarGrid> createState() => _CalendarGridState();
}

class _CalendarGridState extends State<CalendarGrid>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  late final _expansion = AnimationController(vsync: this);
  bool month = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _expansion.dispose();
    super.dispose();
  }

  void _settle(bool expanded) {
    if (month != expanded) setState(() => month = expanded);
    final target = expanded ? 1.0 : 0.0;
    final duration = calendarMotion(context);
    if (duration == Duration.zero) {
      _expansion.value = target;
    } else {
      _expansion.animateTo(
        target,
        duration: duration,
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final selected = widget.selected;
    final today = widget.today;
    final onSelected = widget.onSelected;
    final rowHeight =
        48.0 + (MediaQuery.textScalerOf(context).scale(16) - 16).clamp(0, 30);
    final first = _monday(DateTime.utc(selected.year, selected.month));
    final selectedRow = selected.difference(first).inDays ~/ 7;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label =
        _months[selected.month - 1] +
        (selected.year == today.year ? '' : ' ${selected.year}');

    void step(int direction) {
      onSelected(
        month
            ? DateTime.utc(
                selected.year,
                selected.month + direction,
              ).withClampedDay(selected.day)
            : selected.add(Duration(days: direction * 7)),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      dragStartBehavior: DragStartBehavior.down,
      onVerticalDragStart: (_) => _expansion.stop(),
      onVerticalDragUpdate: (details) {
        _expansion.value += details.primaryDelta! / (rowHeight * 5);
      },
      onVerticalDragCancel: () {
        if (!_expansion.isAnimating && _expansion.value != (month ? 1 : 0)) {
          _settle(month);
        }
      },
      onVerticalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        _settle(
          velocity.abs() > 350
              ? velocity > 0
              : _expansion.value > (month ? .7 : .3),
        );
      },
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(26),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: month ? 'Предыдущий месяц' : 'Предыдущая неделя',
                    onPressed: () => step(-1),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Expanded(
                    child: TextButton(
                      onPressed: () async {
                        final date = await showModalBottomSheet<DateTime>(
                          context: context,
                          showDragHandle: true,
                          useSafeArea: true,
                          builder: (_) =>
                              _MonthSheet(selected: selected, today: today),
                        );
                        if (context.mounted && date != null) onSelected(date);
                      },
                      child: AnimatedSwitcher(
                        duration: calendarMotion(context),
                        child: Row(
                          key: ValueKey(label),
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            const Icon(Icons.expand_more_rounded, size: 18),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: month ? 'Следующий месяц' : 'Следующая неделя',
                    onPressed: () => step(1),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              Row(
                children: [
                  for (final name in _weekdays)
                    Expanded(
                      child: Center(
                        child: Text(
                          name,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              // Keep the selected week in view as the other five rows unfold.
              AnimatedBuilder(
                animation: _expansion,
                child: _Pager(
                  key: const ValueKey(true),
                  grid: widget,
                  month: true,
                  rowHeight: rowHeight,
                ),
                builder: (context, fullMonth) {
                  final progress = _expansion.value;
                  if (progress == 0) {
                    return _Pager(
                      key: const ValueKey(false),
                      grid: widget,
                      month: false,
                      rowHeight: rowHeight,
                    );
                  }
                  return ClipRect(
                    child: Align(
                      alignment: Alignment(0, selectedRow * 2 / 5 - 1),
                      heightFactor: (1 + progress * 5) / 6,
                      child: fullMonth,
                    ),
                  );
                },
              ),
              Semantics(
                button: true,
                label: month ? 'Свернуть до недели' : 'Развернуть месяц',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _settle(!month),
                  child: SizedBox(
                    height: 24,
                    width: double.infinity,
                    child: Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: colors.outlineVariant,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

extension on DateTime {
  DateTime withClampedDay(int value) => DateTime.utc(
    year,
    month,
    value.clamp(1, DateUtils.getDaysInMonth(year, month)),
  );
}

class _Pager extends StatefulWidget {
  const _Pager({
    super.key,
    required this.grid,
    required this.month,
    required this.rowHeight,
  });
  final bool month;
  final double rowHeight;
  final CalendarGrid grid;
  @override
  State<_Pager> createState() => _PagerState();
}

class _PagerState extends State<_Pager> {
  static final _epoch = DateTime.utc(1);
  CalendarGrid get grid => widget.grid;
  late final PageController controller;
  // Retain marks for the current page and its neighbours while selecting dates.
  final _pages = <DateTime, Map<DateTime, List<CalendarEntry>>>{};
  int _index(DateTime date) => widget.month
      ? (date.year - 1) * 12 + date.month - 1
      : _monday(date).difference(_epoch).inDays ~/ 7;
  DateTime _start(int page) => widget.month
      ? DateTime.utc(1, page + 1)
      : _epoch.add(Duration(days: 7 * page));

  @override
  void initState() {
    super.initState();
    controller = PageController(
      initialPage: _index(grid.selected),
      keepPage: false,
    );
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_Pager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.grid.schedule != grid.schedule) _pages.clear();
    if (oldWidget.grid.selected == grid.selected || !controller.hasClients) {
      return;
    }
    final target = _index(grid.selected);
    final current = controller.page!.round();
    if (current == target) return;
    final duration = calendarMotion(context);
    if (duration == Duration.zero || (target - current).abs() > 1) {
      controller.jumpToPage(target);
    } else {
      controller.animateToPage(
        target,
        duration: duration,
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final rowHeight = widget.rowHeight;
    final rows = widget.month ? 6 : 1;
    return SizedBox(
      height: rows * rowHeight,
      child: PageView.builder(
        key: const ValueKey('calendar-pages'),
        controller: controller,
        onPageChanged: (page) {
          if (page == _index(grid.selected)) return;
          final start = _start(page);
          grid.onSelected(
            widget.month
                ? start.withClampedDay(grid.selected.day)
                : start.add(Duration(days: grid.selected.weekday - 1)),
          );
        },
        itemBuilder: (context, index) {
          final start = _start(index);
          final first = _monday(start);
          final marks = _pages.putIfAbsent(
            first,
            () => grid.schedule.page(first, rows * 7),
          );
          if (_pages.length > 3) {
            _pages.removeWhere(
              (key, _) =>
                  key.difference(first).inDays.abs() > (widget.month ? 35 : 7),
            );
          }
          return Column(
            children: [
              for (var row = 0; row < rows; row++)
                SizedBox(
                  height: rowHeight,
                  child: Row(
                    children: [
                      for (var i = 0; i < 7; i++)
                        Expanded(
                          child: _day(
                            first.add(Duration(days: row * 7 + i)),
                            start,
                            marks,
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _day(
    DateTime date,
    DateTime start,
    Map<DateTime, List<CalendarEntry>> marks,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selected = date == grid.selected;
    final today = date == grid.today;
    final outside = widget.month && date.month != start.month;
    final events = marks[date] ?? const <CalendarEntry>[];
    final textColor = selected
        ? colors.onPrimary
        : today
        ? colors.primary
        : outside
        ? colors.outline
        : colors.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      label: [
        MaterialLocalizations.of(context).formatFullDate(date),
        if (today) 'Сегодня',
        if (events.isNotEmpty) 'Событий: ${events.length}',
      ].join(', '),
      child: InkWell(
        key: ValueKey(date),
        borderRadius: BorderRadius.circular(18),
        onTap: () => grid.onSelected(date),
        child: ExcludeSemantics(
          child: AnimatedContainer(
            duration: calendarMotion(context),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: selected
                  ? colors.primary
                  : today
                  ? colors.primaryContainer
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(17),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${date.day}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: textColor,
                        fontWeight: selected || today || events.isNotEmpty
                            ? FontWeight.w800
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                SizedBox(
                  height: 5,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 2,
                    children: [
                      for (final entry in events.take(3))
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: calendarColor(context, entry),
                            shape: BoxShape.circle,
                            border: selected
                                ? Border.all(color: colors.onPrimary, width: .8)
                                : null,
                          ),
                          child: const SizedBox.square(dimension: 5),
                        ),
                    ],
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

class _MonthSheet extends StatefulWidget {
  const _MonthSheet({required this.selected, required this.today});
  final DateTime selected, today;

  @override
  State<_MonthSheet> createState() => _MonthSheetState();
}

class _MonthSheetState extends State<_MonthSheet> {
  late int year = widget.selected.year;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Предыдущий год',
                  onPressed: year > 1 ? () => setState(() => year--) : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Text(
                    '$year',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Следующий год',
                  onPressed: () => setState(() => year++),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (int row = 0; row < 4; row++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  spacing: 8,
                  children: [
                    for (int i = 1; i <= 3; i++)
                      Expanded(
                        child: monthButton(context, row * 3 + i, colors),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget monthButton(BuildContext context, int number, ColorScheme colors) {
    final date = DateTime.utc(year, number);
    final selected = DateUtils.isSameMonth(widget.selected, date);
    final current = DateUtils.isSameMonth(widget.today, date);
    return FilledButton(
      key: ValueKey(('month', number)),
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        backgroundColor: selected
            ? colors.primary
            : colors.surfaceContainerHighest,
        foregroundColor: selected ? colors.onPrimary : colors.onSurface,
        side: current ? BorderSide(color: colors.primary) : null,
      ),
      onPressed: () =>
          Navigator.pop(context, date.withClampedDay(widget.selected.day)),
      child: FittedBox(fit: BoxFit.scaleDown, child: Text(_months[number - 1])),
    );
  }
}
