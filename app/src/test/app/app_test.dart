import 'package:dvizzh_app/app/app_router.dart';
import 'package:dvizzh_app/app/dvizzh_app.dart';
import 'package:dvizzh_app/design_system/floating_list_panel.dart';
import 'package:dvizzh_app/features/events/presentation/map/raster_event_map.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_api.dart';

Future<void> _pumpApp(WidgetTester tester, {bool clusterEvents = false}) =>
    tester.pumpWidget(
      UncontrolledProviderScope(
        container: createApiTestContainer(clusterEvents: clusterEvents),
        child: const DvizzhApp(),
      ),
    );

Future<void> _openMapEvent(
  WidgetTester tester,
  String title, {
  bool fromMarker = false,
}) async {
  if (!fromMarker) {
    await tester.tap(find.text('События на карте'));
    await tester.pumpAndSettle();
  }
  await tester.tap(fromMarker ? find.byTooltip(title) : find.text(title));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Открыть событие'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('A group opens inside the sheet while its map marker remains', (
    tester,
  ) async {
    await _pumpApp(tester, clusterEvents: true);
    await tester.pumpAndSettle();
    final header = find.text('События на карте');
    await tester.tap(header);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Группа событий'));
    await tester.pumpAndSettle();
    expect(find.text('Группа · 2'), findsOneWidget);
    expect(find.byTooltip('2 событий'), findsOneWidget);
    expect(
      find.text('Городская прогулка по набережным').hitTestable(),
      findsOneWidget,
    );
    expect(find.text('Книжный клуб'), findsNothing);
    await tester.tap(find.text('Все события в области'));
    await tester.pumpAndSettle();
    expect(header, findsOneWidget);
    expect(find.text('Группа событий').hitTestable(), findsOneWidget);
  });

  testWidgets('Guests receive and accept invitations through the inbox', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.person_outline));
    await tester.pumpAndSettle();

    Future<void> login(String username) async {
      await tester.tap(find.text('Войти'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(0), username);
      await tester.enterText(find.byType(TextFormField).at(1), 'demo12345');
      await tester.tap(find.text('Войти'));
      await tester.pumpAndSettle();
    }

    await login('maria');
    await tester.tap(find.byIcon(Icons.explore_outlined));
    await tester.pumpAndSettle();
    const eventTitle = 'Городская прогулка по набережным';
    await _openMapEvent(tester, eventTitle);
    await tester.tap(find.text('Приглашения на событие'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Пригласить'));
    await tester.pumpAndSettle();
    expect(find.text('Отправлено'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.person_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Выйти'));
    await tester.pumpAndSettle();
    await login('demo');
    await tester.tap(find.byIcon(Icons.explore_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Уведомления'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Приглашения'));
    await tester.pumpAndSettle();
    expect(find.text(eventTitle), findsOneWidget);
    await tester.tap(find.text('Принять приглашение'));
    await tester.pumpAndSettle();
    expect(find.text('Приглашений пока нет.'), findsOneWidget);
  });

  testWidgets('A draft can be saved, reopened and published', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1700);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    const channel = MethodChannel('flutter_timezone');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => 'Europe/Moscow');
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Мои события'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'demo');
    await tester.enterText(find.byType(TextFormField).at(1), 'demo12345');
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Создать событие'));
    await tester.pumpAndSettle();
    const title = 'Демо-встреча на набережной';
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Название события'),
      title,
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Адрес или заведение'),
      'Дворцовая площадь',
    );
    final save = find.text('Сохранить черновик');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Черновик'), findsOneWidget);
    await tester.tap(find.text('Открыть черновик'));
    await tester.pumpAndSettle();
    final publish = find.text('Опубликовать');
    await tester.ensureVisible(publish);
    await tester.pumpAndSettle();
    await tester.tap(publish);
    await tester.pumpAndSettle();
    expect(find.text('Черновик'), findsNothing);
    expect(find.text(title), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.explore_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('События на карте'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Все события'));
    await tester.pumpAndSettle();
    expect(find.text(title), findsOneWidget);
  });

  testWidgets('Participation shows up in the personal list and calendar', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    const title = 'Городская прогулка по набережным';
    await _openMapEvent(tester, title);
    await tester.tap(find.text('Участвовать'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'demo');
    await tester.enterText(find.byType(TextFormField).at(1), 'demo12345');
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();
    expect(find.text('Участие подтверждено'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Мои события'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Участвую'));
    await tester.pumpAndSettle();
    expect(find.text(title), findsOneWidget);
    await tester.tap(find.text('Календарь'));
    await tester.pumpAndSettle();
    final picker = tester.widget<CalendarDatePicker>(
      find.byType(CalendarDatePicker),
    );
    final tomorrow = DateTime.now().toUtc().add(
      const Duration(days: 1, hours: 3),
    );
    picker.onDateChanged(DateTime(tomorrow.year, tomorrow.month, tomorrow.day));
    await tester.pumpAndSettle();
    expect(find.text(title), findsOneWidget);
  });

  testWidgets('Search filters the map and its expandable event list', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Поиск и фильтры'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'настольных');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    final header = find.text('События на карте');
    final grip = find
        .ancestor(of: header, matching: find.byType(InkWell))
        .first;
    final map = find.byType(RasterEventMap);
    final mapBounds = tester.getRect(map);
    final compactWidth = tester.getSize(grip).width;
    await tester.drag(header, const Offset(0, -135));
    await tester.pumpAndSettle();
    expect(tester.getSize(grip).width, greaterThan(compactWidth));
    expect(tester.getRect(map), mapBounds);
    expect(find.text('Вечер настольных игр').hitTestable(), findsOneWidget);
    expect(find.text('Городская прогулка по набережным'), findsNothing);
    expect(find.byTooltip('Вечер настольных игр'), findsOneWidget);
    expect(find.byTooltip('Городская прогулка по набережным'), findsNothing);
    await tester.drag(header, const Offset(0, 180));
    await tester.pumpAndSettle();
    expect(tester.getSize(grip).width, compactWidth);
    expect(tester.getRect(map), mapBounds);
    await _openMapEvent(tester, 'Вечер настольных игр', fromMarker: true);
    expect(find.widgetWithText(AppBar, 'Событие'), findsOneWidget);
  });

  testWidgets('Guest logs in and resumes saving an event', (tester) async {
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    const title = 'Городская прогулка по набережным';
    await _openMapEvent(tester, title);
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'demo');
    await tester.enterText(find.byType(TextFormField).at(1), 'demo12345');
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();
    expect(find.text('Убрать из сохранённых'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Мои события'));
    await tester.pumpAndSettle();
    expect(find.text(title), findsOneWidget);
  });

  testWidgets('Opening event details preserves the map and its preview', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    const title = 'Городская прогулка по набережным';
    await _openMapEvent(tester, title);
    final card = find.text(title);
    expect(find.text('Событие'), findsOneWidget);
    expect(card, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);
    expect(find.byType(FloatingListPanel), findsOneWidget);
  });

  testWidgets('Unrecognized routes can return to the start screen', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    expect(find.byType(FloatingListPanel), findsOneWidget);

    final context = tester.element(find.byType(DvizzhApp));
    ProviderScope.containerOf(context).read(appRouterProvider).go('/missing');
    await tester.pumpAndSettle();
    expect(find.text('Страница не найдена'), findsOneWidget);

    await tester.tap(find.text('На главную'));
    await tester.pumpAndSettle();
    expect(find.byType(FloatingListPanel), findsOneWidget);
  });
}
