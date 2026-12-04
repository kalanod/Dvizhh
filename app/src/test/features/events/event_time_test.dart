import 'package:dvizzh_app/design_system/app_date.dart';
import 'package:dvizzh_app/features/events/data/event_dto.dart';
import 'package:dvizzh_app/features/events/presentation/event_time.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/mock/mock_server.dart';

void main() {
  testWidgets('Date labels omit only the current year', (tester) async {
    final today = DateTime(2026, 12, 4);
    final current = DateTime(2026, 1, 2);
    final past = DateTime(2025, 1, 2);
    final future = DateTime(2027, 1, 2);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: const [Locale('ru')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
          builder: (context) => Column(
            children: [
              for (final date in [current, past, future])
                Text(appReadableDate(context, date, today: today)),
            ],
          ),
        ),
      ),
    );

    expect(appCompactDate(current, today: today), '02.01');
    expect(appCompactDate(past, today: today), '02.01.2025');
    expect(appCompactDate(future, today: today), '02.01.2027');
    expect(find.textContaining('2026'), findsNothing);
    expect(find.textContaining('2025'), findsOneWidget);
    expect(find.textContaining('2027'), findsOneWidget);
  });
  test(
    'The compact date includes the year only outside the event-local year',
    () {
      final event = decodeEvent(
        MockServer().eventFor('event-1', null)
          ..['starts_at'] = '2026-12-31T21:15:00Z',
      );

      expect(
        eventDayLabel(event, now: DateTime.utc(2026, 12, 31, 22)),
        '01.01',
      );
      expect(
        eventDayLabel(event, now: DateTime.utc(2026, 12, 31, 20)),
        '01.01.2027',
      );
    },
  );
}
