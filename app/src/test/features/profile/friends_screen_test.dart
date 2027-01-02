import 'package:dio/dio.dart';
import 'package:dvizzh_app/design_system/app_segmented_control.dart';
import 'package:dvizzh_app/features/auth/presentation/session_provider.dart';
import 'package:dvizzh_app/features/profile/presentation/friends_providers.dart';
import 'package:dvizzh_app/features/profile/presentation/friends_screen.dart';
import 'package:dvizzh_app/features/profile/presentation/user_list.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_api.dart';

void main() {
  for (final incoming in [true, false]) {
    testWidgets('Friend requests use the list response (incoming: $incoming)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final lookups = <String>[];
      final container = createApiTestContainer(
        interceptor: InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.method == 'GET' &&
                options.uri.path.endsWith('/friends/friend')) {
              lookups.add(options.path);
            }
            handler.next(options);
          },
        ),
      );
      await tester.runAsync(() async {
        await container.read(sessionProvider.future);
        final session = container.read(sessionProvider.notifier);
        await session.login(incoming ? 'maria' : 'demo', 'demo12345');
        final repo = container.read(friendsRepositoryProvider);
        final viewer = incoming ? 'friend' : 'demo-user';
        final other = incoming ? 'demo-user' : 'friend';
        await repo.remove(viewer, other);
        await repo.request(viewer, other);
        if (incoming) {
          await session.logout();
          await session.login('demo', 'demo12345');
        }
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: FriendsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(incoming ? 'Входящие' : 'Исходящие'));
      await tester.pumpAndSettle();
      expect(find.byType(UserList), findsOneWidget);
      expect(find.text('@maria'), findsOneWidget);
      expect(lookups, isEmpty);
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(ListTile, '@maria'),
          matching: find.byTooltip(
            incoming ? 'Принять в друзья' : 'Отменить заявку',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('@maria'), findsNothing);
      if (incoming) {
        expect(find.byTooltip('Принять в друзья'), findsOneWidget);
        await tester.tap(find.byTooltip('Отклонить'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Заявок пока нет.'), findsOneWidget);
      if (incoming) {
        await tester.tap(
          find.descendant(
            of: find.byWidgetPredicate(
              (widget) => widget is AppSegmentedControl,
            ),
            matching: find.text('Друзья'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.person_rounded), findsOneWidget);
        Future<void> openConfirmation() async {
          await tester.tap(find.byTooltip('Удалить из друзей'));
          // The row stays busy while the modal awaits a decision.
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(find.byType(AlertDialog), findsOneWidget);
        }

        await openConfirmation();
        await tester.tap(find.text('Отмена'));
        await tester.pumpAndSettle();
        expect(find.text('@maria'), findsOneWidget);
        await openConfirmation();
        await tester.tap(find.text('Удалить'));
        await tester.pumpAndSettle();
        expect(find.text('@maria'), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
