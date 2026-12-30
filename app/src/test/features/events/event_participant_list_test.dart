import 'package:dvizzh_app/features/auth/presentation/session_provider.dart';
import 'package:dvizzh_app/features/events/presentation/event_organizer.dart';
import 'package:dvizzh_app/features/events/presentation/event_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_api.dart';

void main() {
  for (final accept in [true, false]) {
    testWidgets(
      'Organizer reviews a request on a narrow screen (accept: $accept)',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final container = createApiTestContainer();
        await tester.runAsync(() async {
          await container.read(sessionProvider.future);
          final session = container.read(sessionProvider.notifier);
          await session.login('demo', 'demo12345');
          await container
              .read(eventRepositoryProvider)
              .join('event-2', 'demo-user');
          await session.logout();
          await session.login('maria', 'demo12345');
        });
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: accept ? ThemeData.dark() : ThemeData.light(),
              home: const EventRequestsScreen(id: 'event-2'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Заявки'), findsOneWidget);
        expect(find.text('@demo'), findsOneWidget);
        expect(find.text('Д'), findsOneWidget);
        expect(find.text('1'), findsOneWidget);
        await tester.tap(
          find.byTooltip(accept ? 'Принять заявку' : 'Отклонить заявку'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Заявки'), findsNothing);
        expect(find.text('@demo'), accept ? findsOneWidget : findsNothing);
        expect(
          find.text(accept ? 'Участники' : 'Пока нет участников и заявок'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
