import 'package:dvizzh_app/app/app_router.dart';
import 'package:dvizzh_app/app/dvizzh_app.dart';
import 'package:dvizzh_app/design_system/app_field_frame.dart';
import 'package:dvizzh_app/features/auth/presentation/session_provider.dart';
import 'package:dvizzh_app/features/events/presentation/discovery_screen.dart';
import 'package:dvizzh_app/features/events/presentation/event_detail_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/memory_refresh_token_store.dart';
import '../support/mock/mock_api_adapter.dart';
import '../support/test_api.dart';

Future<ProviderContainer> launch(WidgetTester tester) async {
  final container = createApiTestContainer();
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const DvizzhApp()),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  final fields = find.byType(TextFormField);
  Future<void> tap(WidgetTester tester, String label) async {
    final button = find.text(label);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, int index, String text) async {
    await tester.ensureVisible(fields.at(index));
    await tester.enterText(fields.at(index), text);
    await tester.pumpAndSettle();
  }

  testWidgets('A saved refresh token opens the app without a second login', (
    tester,
  ) async {
    final adapter = MockApiAdapter();
    final store = MemoryRefreshTokenStore();
    final first = createApiTestContainer(adapter: adapter, tokenStore: store);
    await tester.runAsync(() async {
      await first.read(sessionProvider.future);
      await first.read(sessionProvider.notifier).login('demo', 'demo12345');
    });
    final next = createApiTestContainer(adapter: adapter, tokenStore: store);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: next, child: const DvizzhApp()),
    );
    expect(find.byType(DiscoveryScreen), findsNothing);
    expect(find.text('Войти'), findsNothing);
    await tester.pumpAndSettle();
    expect(next.read(sessionProvider).value?.username, 'demo');
    expect(find.byType(DiscoveryScreen), findsOneWidget);
    expect(find.text('Войти'), findsNothing);
  });
  testWidgets('A protected link waits for login and logout clears the stack', (
    tester,
  ) async {
    final container = await launch(tester);
    final router = container.read(appRouterProvider);
    expect(find.text('Вход'), findsOneWidget);
    expect(find.byType(DiscoveryScreen, skipOffstage: false), findsNothing);
    router.go('/events/event-1');
    await tester.pumpAndSettle();
    expect(find.byType(EventDetailScreen, skipOffstage: false), findsNothing);
    await tap(tester, 'Войти');
    expect(find.text('Введите пароль'), findsOneWidget);
    expect(
      tester
          .widgetList<AppFieldFrame>(find.byType(AppFieldFrame))
          .every((field) => field.hasError),
      isTrue,
    );
    await enter(tester, 0, 'demo');
    await enter(tester, 1, 'bad');
    final password = find.byType(EditableText).last;
    expect(tester.widget<EditableText>(password).obscureText, isTrue);
    await tester.tap(find.byTooltip('Показать пароль'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(password).obscureText, isFalse);
    await tap(tester, 'Войти');
    expect(find.text('Неверный никнейм, почта или пароль'), findsOneWidget);
    await enter(tester, 1, 'demo12345');
    expect(find.text('Неверный никнейм, почта или пароль'), findsNothing);
    await tap(tester, 'Войти');
    expect(find.byType(EventDetailScreen), findsOneWidget);
    router.push('/profile');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Настройки'));
    await tester.pumpAndSettle();
    await tap(tester, 'Выйти');
    expect(find.text('Вход'), findsOneWidget);
    expect(router.canPop(), isFalse);
    expect(find.byType(EventDetailScreen, skipOffstage: false), findsNothing);
  });
  testWidgets('Registration validates while typing on a narrow phone', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 540));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final container = await launch(tester);
    await tap(tester, 'Зарегистрироваться');
    expect(fields, findsNWidgets(4));
    await enter(tester, 0, 'я');
    expect(find.textContaining('латинские буквы'), findsOneWidget);
    await enter(tester, 0, 'new_account');
    await enter(tester, 1, 'Андрей');
    await enter(tester, 2, 'me@');
    expect(find.textContaining('Проверьте адрес'), findsOneWidget);
    await enter(tester, 2, '');
    await enter(tester, 3, '123');
    expect(find.textContaining('Сейчас 3'), findsOneWidget);
    await enter(tester, 3, 'good_password');
    expect(find.textContaining('Сейчас 3'), findsNothing);
    await tap(tester, 'Создать аккаунт');
    expect(container.read(sessionProvider).value?.username, 'new_account');
    expect(find.byType(DiscoveryScreen), findsOneWidget);
    expect(container.read(appRouterProvider).canPop(), isFalse);
  });
}
