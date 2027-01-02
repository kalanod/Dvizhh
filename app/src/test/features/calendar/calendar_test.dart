import 'package:dvizzh_app/features/calendar/domain/calendar_schedule.dart';
import 'package:dvizzh_app/features/calendar/presentation/calendar_grid.dart';
import 'package:dvizzh_app/features/events/domain/participation.dart';
import 'package:dvizzh_app/features/events/domain/event.dart';
import 'package:dvizzh_app/features/events/domain/participation_type.dart';
import 'package:dvizzh_app/features/events/presentation/event_time.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

CalendarEntry entry(DateTime start, [DateTime? end]) {
  final event = Event(
    id: 'event',
    occurrenceId: 'occurrence',
    title: 'Прогулка',
    description: '',
    startsAt: start,
    endsAt: end,
    timezone: 'Europe/Moscow',
    allDay: false,
    format: 'OFFLINE',
    place: null,
    tags: [],
    coverUrl: null,
    coverMediaId: null,
    status: 'PUBLISHED',
    participationType: ParticipationType.open,
    organizer: null,
    isFavorite: false,
    participationStatus: ParticipationStatus.going,
    participantsCount: 1,
    onlineUrl: null,
    priceType: 'FREE',
    price: '0',
    capacity: null,
  );
  return CalendarEntry(
    event,
    eventLocalTime(start, event.timezone),
    end == null ? null : eventLocalTime(end, event.timezone),
  );
}

void main() {
  test('Civil dates follow the event zone, with an exclusive midnight end', () {
    final overnight = entry(
      DateTime.utc(2028, 2, 28, 20),
      DateTime.utc(2028, 2, 29, 21),
    );
    final next = entry(DateTime.utc(2028, 2, 29, 22));
    final early = entry(DateTime.utc(2028, 2, 28, 15));
    final days = CalendarSchedule([next, overnight, early]);
    expect(days.on(DateTime.utc(2028, 2, 28)), [early, overnight]);
    expect(days.on(DateTime.utc(2028, 2, 29)), [overnight]);
    expect(days.on(DateTime.utc(2028, 3)), [next]);
    expect(days.after(DateTime.utc(2028, 2, 29)), next);
    expect(days.after(DateTime.utc(2028, 3)), isNull);
    final page = days.page(DateTime.utc(2028, 2, 29), 7);
    expect(page.keys, [DateTime.utc(2028, 2, 29), DateTime.utc(2028, 3)]);
  });
  testWidgets(
    'Week and month navigation keep the date across leap day and year changes',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final today = DateTime.utc(2028, 1, 31);
      var selected = today;
      final schedule = CalendarSchedule([entry(DateTime.utc(2028, 2, 29, 15))]);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => CalendarGrid(
                schedule: schedule,
                selected: selected,
                today: today,
                onSelected: (date) => update(() => selected = date),
              ),
            ),
          ),
        ),
      );
      final grid = find.byType(CalendarGrid);
      final collapsed = tester.getSize(grid).height;
      final cancelled = await tester.startGesture(tester.getCenter(grid));
      await cancelled.moveBy(const Offset(0, 56));
      await tester.pump();
      await cancelled.cancel();
      await tester.pumpAndSettle();
      expect(tester.getSize(grid).height, collapsed);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(ValueKey(today))),
      );
      await gesture.moveBy(const Offset(0, 100));
      await tester.pump();
      expect(tester.getSize(grid).height, closeTo(collapsed + 100, 1));
      expect(find.byKey(ValueKey(today)).hitTestable(), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Следующий месяц'));
      await tester.pumpAndSettle();
      expect(selected, DateTime.utc(2028, 2, 29));
      expect(find.bySemanticsLabel(RegExp('Событий: 1')), findsOneWidget);
      await tester.tap(find.text('Февраль'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Следующий год'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey(('month', 2))));
      await tester.pumpAndSettle();
      expect(selected, DateTime.utc(2029, 2, 28));
      await tester.drag(grid, const Offset(0, -160));
      await tester.pumpAndSettle();
      expect(tester.getSize(grid).height, collapsed);
      expect(selected, DateTime.utc(2029, 2, 28));
      await tester.drag(
        find.byKey(const ValueKey('calendar-pages')),
        const Offset(-240, 0),
      );
      await tester.pumpAndSettle();
      expect(selected, DateTime.utc(2029, 3, 7));
      await tester.tap(find.byKey(ValueKey(DateTime.utc(2029, 3, 5))));
      await tester.pumpAndSettle();
      expect(selected, DateTime.utc(2029, 3, 5));
      expect(tester.takeException(), isNull);
    },
  );
}
