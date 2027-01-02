import 'package:dvizzh_app/features/events/domain/participation.dart';
import 'package:dvizzh_app/features/events/presentation/event_editor_providers.dart';
import 'package:dvizzh_app/features/events/presentation/map/map_event_peek.dart';
import 'package:dvizzh_app/features/events/presentation/map/map_marker_hold_controller.dart';
import 'package:dvizzh_app/features/events/presentation/participation_actions.dart';
import 'package:dvizzh_app/features/auth/presentation/session_provider.dart';
import 'package:dvizzh_app/features/events/presentation/event_participants.dart';
import 'package:dvizzh_app/features/events/presentation/event_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_api.dart';

void main() {
  testWidgets(
    'Exclusion is visible on the card and the map without a join button',
    (tester) async {
      final container = createApiTestContainer();
      final events = container.read(eventRepositoryProvider);
      const id = 'event-1';
      final event = await tester.runAsync(() async {
        await container.read(sessionProvider.future);
        final session = container.read(sessionProvider.notifier);
        await session.login('demo', 'demo12345');
        await events.join(id, 'demo-user');
        await session.logout();
        await session.login('maria', 'demo12345');
        await container
            .read(eventEditorProvider)
            .manageParticipant(
              id,
              'demo-user',
              'friend',
              ParticipantAction.exclude,
            );
        await session.logout();
        await session.login('demo', 'demo12345');
        return events.get(id, viewerId: 'demo-user');
      });
      expect(event!.participationStatus, ParticipationStatus.rejected);
      expect(event.availableActions, isEmpty);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  ParticipationActions(event: event),
                  Expanded(
                    child: MapEventPeek(
                      preview: HeldMapEvent(
                        id: id,
                        title: event.title,
                        event: event,
                      ),
                      targetKeys: {
                        for (final target in MapPeekTarget.values)
                          target: GlobalKey(),
                      },
                      hovered: null,
                      toolbarBottom: 0,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Заявка отклонена'), findsNWidgets(2));
      expect(find.text('Подать заявку'), findsNothing);
      expect(find.text('Участвовать'), findsNothing);
    },
  );

  testWidgets(
    'Viewer can search hosts but cannot manage invitations or requests',
    (tester) async {
      final container = createApiTestContainer();
      await tester.runAsync(() async {
        await container.read(sessionProvider.future);
        await container
            .read(sessionProvider.notifier)
            .login('demo', 'demo12345');
        await container
            .read(eventRepositoryProvider)
            .join('event-2', 'demo-user');
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: EventParticipantsScreen(id: 'event-2'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Пригласить участника'), findsNothing);
      expect(find.text('Заявки'), findsNothing);
      expect(find.text('@demo'), findsNothing);
      expect(find.byIcon(Icons.person_rounded), findsOneWidget);
      expect(find.byIcon(Icons.star_rounded), findsOneWidget);
      final field = find.byType(EditableText);
      for (final term in [' МАР ', '@MarIa', 'nobody']) {
        await tester.enterText(field, term);
        await tester.pumpAndSettle();
        expect(
          find.text('@maria'),
          term == 'nobody' ? findsNothing : findsOneWidget,
        );
      }
      expect(find.text('Никого не нашли'), findsOneWidget);
      await tester.tap(find.byTooltip('Очистить поиск'));
      await tester.pumpAndSettle();
      expect(find.text('@maria'), findsOneWidget);
    },
  );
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
              home: const EventParticipantsScreen(id: 'event-2'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Заявки'), findsOneWidget);
        expect(find.text('@demo'), findsOneWidget);
        expect(find.text('Д'), findsOneWidget);
        expect(find.byIcon(Icons.star_rounded), findsOneWidget);
        await tester.tap(
          find.byTooltip(accept ? 'Подтвердить заявку' : 'Отклонить заявку'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Заявки'), findsNothing);
        expect(find.text('@demo'), accept ? findsOneWidget : findsNothing);
        expect(find.text('Идут'), accept ? findsOneWidget : findsNothing);
        if (accept) {
          expect(find.byTooltip('Действия'), findsOneWidget);
          await tester.tap(find.byTooltip('Исключить'));
          await tester.pumpAndSettle();
          expect(find.text('Идут'), findsNothing);
        }
        await tester.tap(find.text('Отклонённые'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Восстановить участие'));
        await tester.pumpAndSettle();
        expect(find.text('Идут'), findsOneWidget);
        await tester.tap(find.byTooltip('Действия'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Посетил'));
        await tester.pumpAndSettle();
        expect(find.text('Посетили'), findsOneWidget);
        expect(find.text('@maria'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
