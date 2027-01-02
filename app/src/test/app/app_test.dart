import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dvizzh_app/app/app_router.dart';
import 'package:dvizzh_app/app/dvizzh_app.dart';
import 'package:dvizzh_app/core/platform/device_location.dart';
import 'package:dvizzh_app/design_system/app_segmented_control.dart';
import 'package:dvizzh_app/design_system/app_text_field.dart';
import 'package:dvizzh_app/design_system/floating_list_panel.dart';
import 'package:dvizzh_app/features/auth/presentation/session_provider.dart';
import 'package:dvizzh_app/features/calendar/presentation/calendar_grid.dart';
import 'package:dvizzh_app/features/events/domain/participation_type.dart';
import 'package:dvizzh_app/features/events/presentation/discovery_options.dart';
import 'package:dvizzh_app/features/events/presentation/event_detail_screen.dart';
import 'package:dvizzh_app/features/events/presentation/event_filters_sheet.dart';
import 'package:dvizzh_app/features/events/presentation/event_hero_cover.dart';
import 'package:dvizzh_app/features/events/presentation/event_providers.dart';
import 'package:dvizzh_app/features/events/presentation/map/discovery_toolbar.dart';
import 'package:dvizzh_app/features/events/presentation/map/event_map_list.dart';
import 'package:dvizzh_app/features/events/presentation/map/event_map_surface.dart';
import 'package:dvizzh_app/features/events/presentation/map/map_cover_media.dart';
import 'package:dvizzh_app/features/events/presentation/map/map_edge_zoom.dart';
import 'package:dvizzh_app/features/events/presentation/map/map_event_peek.dart';
import 'package:dvizzh_app/features/events/presentation/map/map_marker_icon.dart';
import 'package:dvizzh_app/features/events/presentation/map/map_marker_hold_controller.dart';
import 'package:dvizzh_app/features/events/presentation/map/map_user_dot.dart';
import 'package:dvizzh_app/features/my_events/domain/my_events_repository.dart';
import 'package:dvizzh_app/features/settings/presentation/app_theme_mode.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../support/mock/mock_api_adapter.dart';
import '../support/mock/mock_server.dart';
import '../support/test_api.dart';
import '../support/test_event_map.dart';

Future<ProviderContainer> _signedIn(
  WidgetTester tester,
  ProviderContainer container, [
  String username = 'demo',
]) async {
  await tester.runAsync(() async {
    await container.read(sessionProvider.future);
    await container.read(sessionProvider.notifier).login(username, 'demo12345');
  });
  return container;
}

Future<void> _pumpApp(
  WidgetTester tester, {
  bool clusterEvents = false,
  DeviceLocationSource? location,
  String? username = 'demo',
}) async {
  final container = createApiTestContainer(
    clusterEvents: clusterEvents,
    location: location ?? _TestLocation(authorized: false),
  );
  if (username != null) await _signedIn(tester, container, username);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const DvizzhApp()),
  );
}

Finder get _toolbarSearchField => find.descendant(
  of: find.byType(DiscoveryToolbar),
  matching: find.byType(TextField),
);

Future<void> _searchMap(WidgetTester tester, String query) async {
  await tester.tap(find.byTooltip('Поиск событий'));
  await tester.pumpAndSettle();
  await tester.enterText(_toolbarSearchField, query);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

Future<void> _openMapEvent(WidgetTester tester, String title) async {
  await tester.tap(find.text('Движи рядом'));
  await tester.pumpAndSettle();
  final row = find.text(title).hitTestable();
  await tester.tap(row);
  await tester.pumpAndSettle();
}

class _TestLocation implements DeviceLocationSource {
  _TestLocation({this.authorized = true});

  final positions = StreamController<DeviceLocationFix>.broadcast();
  bool authorized;
  var accessCalls = 0;
  var watchCalls = 0;
  static const fix = (latitude: 59.942, longitude: 30.314);

  @override
  Future<bool> requestAccess() async {
    accessCalls++;
    final granted = !authorized;
    authorized = true;
    return granted;
  }

  @override
  Stream<DeviceLocationFix?> watchAuthorized() {
    watchCalls++;
    return authorized ? positions.stream : Stream.value(null);
  }

  void emit(DeviceCoordinates coordinates, {Duration age = Duration.zero}) {
    positions.add((
      coordinates: coordinates,
      timestamp: DateTime.now().subtract(age),
    ));
  }
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets(
    'Profile settings persist the theme and display the installed version',
    (tester) async {
      PackageInfo.setMockInitialValues(
        appName: 'Движж',
        packageName: 'app.dvizzh.dvizzh_app',
        version: '1.2.3',
        buildNumber: '45',
        buildSignature: '',
      );
      final system = tester.platformDispatcher;
      system.platformBrightnessTestValue = Brightness.light;
      addTearDown(system.clearPlatformBrightnessTestValue);
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpApp(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.person_outline));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Уведомления'), findsOneWidget);
      expect(find.text('Выйти'), findsNothing);
      await tester.tap(find.byTooltip('Настройки'));
      await tester.pumpAndSettle();
      final version = find.text('Версия 1.2.3 (45)');
      expect(version, findsOneWidget);
      expect(find.text('Выйти'), findsOneWidget);
      Future<void> check(
        String label,
        ThemeMode mode,
        Brightness brightness,
      ) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(Theme.of(tester.element(version)).brightness, brightness);
        expect(await AppThemeMode.load(), mode);
      }

      await check('Тёмная', ThemeMode.dark, Brightness.dark);
      await check('Светлая', ThemeMode.light, Brightness.light);
      system.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(version)).brightness, Brightness.light);
      await check('Система', ThemeMode.system, Brightness.dark);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Настройки'), findsOneWidget);
    },
  );

  testWidgets(
    'The app follows the system theme without resetting the map or sheet',
    (tester) async {
      final system = tester.platformDispatcher;
      system.platformBrightnessTestValue = Brightness.light;
      addTearDown(system.clearPlatformBrightnessTestValue);
      await _pumpApp(tester);
      await tester.pumpAndSettle();

      final toolbar = find.byType(DiscoveryToolbar);
      final systemBars = find
          .ancestor(
            of: toolbar,
            matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          )
          .first;
      final map = find.byType(FlutterMap);
      final mapController = tester.widget<FlutterMap>(map).mapController!;
      final center = mapController.camera.center;
      SystemUiOverlayStyle styles() => tester
          .widget<AnnotatedRegion<SystemUiOverlayStyle>>(systemBars)
          .value;
      expect(Theme.of(tester.element(toolbar)).brightness, Brightness.light);
      expect(styles().statusBarIconBrightness, Brightness.dark);

      system.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();

      final dark = Theme.of(tester.element(toolbar));
      expect(dark.brightness, Brightness.dark);
      expect(
        tester.widget<FlutterMap>(map).options.backgroundColor,
        dark.colorScheme.surfaceContainer,
      );
      expect(tester.widget<FlutterMap>(map).mapController, same(mapController));
      expect(mapController.camera.center, center);
      expect(styles().statusBarIconBrightness, Brightness.light);
      expect(styles().systemNavigationBarIconBrightness, Brightness.light);

      await tester.tap(find.byTooltip('Фильтры'));
      await tester.pumpAndSettle();
      final sheet = find.byType(EventFiltersSheet);
      expect(Theme.of(tester.element(sheet)).brightness, Brightness.dark);
      await tester.tap(find.text('Есть места'));
      await tester.pumpAndSettle();

      system.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(sheet)).brightness, Brightness.light);
      expect(
        tester
            .widget<AppSegmentedControl<bool>>(
              find.widgetWithText(AppSegmentedControl<bool>, 'Есть места'),
            )
            .value,
        isTrue,
      );
      expect(styles().statusBarIconBrightness, Brightness.dark);
    },
  );

  testWidgets('Map initialization without a key shows an error', (
    tester,
  ) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: await _signedIn(
          tester,
          createApiTestContainer(useTestMap: false),
        ),
        child: const DvizzhApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Для карты требуется ключ Яндекс MapKit.'),
      findsOneWidget,
    );
    expect(find.byType(FlutterMap), findsNothing);
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    expect(
      find.text('Для карты требуется ключ Яндекс MapKit.'),
      findsOneWidget,
    );
    expect(find.byType(FlutterMap), findsNothing);
  });

  testWidgets('Android asks for a second back press before exiting', (
    tester,
  ) async {
    var exits = 0;
    bool? frameworkHandlesBack;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') exits++;
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
        frameworkHandlesBack = call.arguments as bool;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    expect(frameworkHandlesBack, isTrue);
    final hint = find.text('Нажмите ещё раз, чтобы выйти');

    await _openMapEvent(tester, 'Городская прогулка по набережным');
    expect(find.byType(EventDetailScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(EventDetailScreen), findsNothing);
    expect(hint, findsNothing);
    expect(exits, 0);

    // The event details leave the list open underneath.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
    expect(exits, 0);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(hint, findsOneWidget);
    expect(exits, 0);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(hint, findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(hint, findsOneWidget);
    expect(exits, 0);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(exits, 1);
  });

  testWidgets(
    'The user dot follows location independently of event markers and camera',
    (tester) async {
      final source = _TestLocation();
      addTearDown(source.positions.close);
      await _pumpApp(tester, location: source);
      await tester.pumpAndSettle();
      final map = find.byType(TestEventMap);
      final renderer = tester.widget<TestEventMap>(map);
      final camera = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!;
      final initialCenter = camera.camera.center;
      final dot = find.byType(MapUserDot);
      expect(dot, findsNothing);
      expect(source.accessCalls, 0);

      source.emit((
        latitude: 59.94,
        longitude: 30.31,
      ), age: const Duration(minutes: 2));
      await tester.pumpAndSettle();
      expect(dot, findsNothing);
      source.emit((latitude: 59.94, longitude: 30.31));
      await tester.pumpAndSettle();
      final first = tester.getCenter(dot);
      source.emit(_TestLocation.fix);
      await tester.pumpAndSettle();
      expect(tester.getCenter(dot), isNot(first));
      expect(camera.camera.center, initialCenter);
      expect(tester.widget<TestEventMap>(map), same(renderer));

      await tester.tap(find.byTooltip('Рядом со мной'));
      await tester.pumpAndSettle();
      expect(source.accessCalls, 1);
      expect(camera.camera.center, const LatLng(59.942, 30.314));
      expect(dot, findsOneWidget);

      camera.move(initialCenter, 13);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Рядом со мной'));
      await tester.pumpAndSettle();
      expect(source.accessCalls, 2);
      expect(source.watchCalls, 1);
      expect(camera.camera.center, const LatLng(59.942, 30.314));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(source.watchCalls, 1);

      await tester.tap(find.byIcon(Icons.calendar_today_outlined));
      await tester.pumpAndSettle();
      expect(source.positions.hasListener, isFalse);
    },
  );

  testWidgets(
    'Granting map location waits for the first fix on the shared stream',
    (tester) async {
      final source = _TestLocation(authorized: false);
      addTearDown(source.positions.close);
      await _pumpApp(tester, location: source);
      await tester.pumpAndSettle();
      expect(source.watchCalls, 1);
      expect(source.positions.hasListener, isFalse);
      await tester.tap(find.byTooltip('Рядом со мной'));
      await tester.pump();
      expect(source.accessCalls, 1);
      expect(source.positions.hasListener, isTrue);
      expect(find.byType(MapUserDot), findsNothing);

      source.emit(_TestLocation.fix);
      await tester.pumpAndSettle();
      final camera = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!
          .camera;
      expect(camera.center, const LatLng(59.942, 30.314));
      expect(find.byType(MapUserDot), findsOneWidget);
      expect(source.watchCalls, 2);
    },
  );

  testWidgets(
    'A map cluster filters the list while events remain individual rows',
    (tester) async {
      await _pumpApp(tester, clusterEvents: true);
      await tester.pumpAndSettle();
      final header = find.text('Движи рядом');
      final rows = find.byType(EventMapList);
      Iterable<String> ids() =>
          tester.widget<EventMapList>(rows).entries.map((event) => event.id);
      await tester.tap(find.byTooltip('2 событий'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Все события в области'), findsOneWidget);
      expect(find.byTooltip('2 событий'), findsOneWidget);
      expect(
        find.text('Городская прогулка по набережным').hitTestable(),
        findsOneWidget,
      );
      expect(find.text('Книжный клуб'), findsNothing);
      expect(ids(), unorderedEquals(['event-1', 'event-2']));
      await tester.tap(find.byTooltip('Все события в области'));
      await tester.pumpAndSettle();
      expect(header, findsOneWidget);
      expect(
        ids(),
        unorderedEquals(['event-1', 'event-2', 'event-3', 'event-4']),
      );
      expect(find.byTooltip('2 событий'), findsOneWidget);
      final second = find.text('Вечер настольных игр').hitTestable();
      expect(second, findsOneWidget);
      await tester.tap(second);
      await tester.pumpAndSettle();
      expect(find.byType(EventDetailScreen), findsOneWidget);
      expect(find.text('Вечер настольных игр'), findsOneWidget);
    },
  );

  testWidgets('Cluster markers travel when splitting and merging', (
    tester,
  ) async {
    await _pumpApp(tester, clusterEvents: true);
    await tester.pumpAndSettle();
    final map = find.byType(TestEventMap);
    final controller = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!;
    final center = controller.camera.center;
    final initialZoom = controller.camera.zoom;
    final group = tester
        .widget<TestEventMap>(map)
        .surface
        .markers
        .singleWhere((marker) => marker.count == 2);
    final parent = LatLng(group.latitude, group.longitude);
    final layers = find.descendant(of: map, matching: find.byType(MarkerLayer));
    Marker? markerAt(String id) => tester
        .widget<MarkerLayer>(layers.first)
        .markers
        .where((marker) => marker.key == ValueKey(id))
        .firstOrNull;
    const eventId = 'point:event-2';

    controller.move(center, 16);
    await tester.pump();
    await tester.pump();
    expect(markerAt(group.id), isNotNull);
    expect(markerAt(eventId)?.point, parent);

    await tester.pump(const Duration(milliseconds: 100));
    final motion = tester.widget<TestEventMap>(map).surface.markerMotion;
    final paths = motion.value.paths;
    expect(paths, contains(eventId));
    await tester.pump(const Duration(milliseconds: 16));
    expect(motion.value.paths, same(paths));
    final splitting = markerAt(eventId)!.point;
    expect(splitting, isNot(parent));
    await tester.pumpAndSettle();
    final destination = markerAt(eventId)!.point;
    expect(destination, isNot(splitting));
    expect(motion.value.paths, isEmpty);
    expect(markerAt(group.id), isNull);

    controller.move(center, initialZoom);
    await tester.pump();
    await tester.pump();
    expect(markerAt(eventId)?.point, destination);
    expect(markerAt(group.id)?.point, parent);
    await tester.pump(const Duration(milliseconds: 100));
    final merging = markerAt(eventId)!.point;
    expect(merging, isNot(destination));
    expect(merging, isNot(parent));
    await tester.pumpAndSettle();
    expect(markerAt(eventId), isNull);
    expect(markerAt(group.id)?.point, parent);
  });

  testWidgets('Guests receive and accept invitations through the inbox', (
    tester,
  ) async {
    await _pumpApp(tester, username: null);
    await tester.pumpAndSettle();
    Future<void> login(String username) async {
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
    final invitations = find.text('Участники');
    await tester.scrollUntilVisible(invitations, 220);
    await tester.pumpAndSettle();
    await tester.tap(invitations);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Пригласить участника'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Пригласить'));
    await tester.pumpAndSettle();
    expect(find.text('Отправлено'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.person_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Настройки'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Выйти'));
    await tester.pumpAndSettle();
    await login('demo');
    await tester.tap(find.byIcon(Icons.person_outline));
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

  testWidgets(
    'Profile actions fit a narrow screen and stay scoped to their owner',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 680));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.binding.platformDispatcher.platformBrightnessTestValue =
          Brightness.dark;
      addTearDown(
        tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
      );
      final container = createApiTestContainer(
        interceptor: InterceptorsWrapper(
          onResponse: (response, handler) {
            if (response.realUri.path == '/api/users/demo-user') {
              response.data = {
                ...response.data as Map<String, dynamic>,
                'display_name': 'Длинное отображаемое имя пользователя',
                'city': 'Санкт-Петербург',
                'bio': 'Люблю походы и настольные игры.',
                'created_at': DateTime.now().toUtc().toIso8601String(),
              };
            }
            handler.next(response);
          },
        ),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const DvizzhApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).at(0), 'demo');
      await tester.enterText(find.byType(TextFormField).at(1), 'demo12345');
      await tester.tap(find.text('Войти'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.person_outline));
      await tester.pumpAndSettle();
      expect(
        find.text('Длинное отображаемое имя пользователя'),
        findsOneWidget,
      );
      expect(find.text('ДО'), findsOneWidget);
      expect(find.text('@demo'), findsOneWidget);
      expect(find.text('Санкт-Петербург'), findsOneWidget);
      expect(find.text('Люблю походы и настольные игры.'), findsOneWidget);
      expect(find.text('На движ уже 1 день'), findsOneWidget);
      expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
      expect(find.byTooltip('Уведомления'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('Редактировать профиль'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(AppBar, 'Редактировать профиль'),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      final friends = find.text('Друзья');
      await tester.ensureVisible(friends);
      await tester.pumpAndSettle();
      expect(find.text('1 друг'), findsOneWidget);
      await tester.tap(friends);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Друзья'), findsOneWidget);

      await tester.tap(find.text('@maria'));
      await tester.pumpAndSettle();
      expect(find.text('@maria'), findsOneWidget);
      expect(find.byTooltip('Редактировать профиль'), findsNothing);
      expect(find.byTooltip('Настройки'), findsNothing);
      expect(find.text('Удалить из друзей'), findsOneWidget);
    },
  );

  testWidgets('A private event is unavailable by its direct route', (
    tester,
  ) async {
    String? client;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: await _signedIn(
          tester,
          createApiTestContainer(
            interceptor: InterceptorsWrapper(
              onResponse: (response, handler) {
                if (response.realUri.path == '/api/events/event-1') {
                  client =
                      response.requestOptions.headers['X-Dvizh-Client']
                          as String?;
                  response.data = {
                    ...response.data as Map<String, dynamic>,
                    'participation_type': 'PRIVATE',
                  };
                }
                handler.next(response);
              },
            ),
          ),
        ),
        child: const DvizzhApp(),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DvizzhApp)),
    );
    container.read(appRouterProvider).go('/events/event-1');
    await tester.pumpAndSettle();
    expect(client, 'flutter');
    expect(find.text('Запрашиваемые данные не найдены.'), findsOneWidget);
    expect(find.text('Городская прогулка по набережным'), findsNothing);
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
    String? legacyEventId;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: await _signedIn(
          tester,
          createApiTestContainer(
            interceptor: InterceptorsWrapper(
              onResponse: (response, handler) {
                if (legacyEventId != null &&
                    response.requestOptions.method == 'GET' &&
                    response.realUri.path.endsWith('/events/$legacyEventId')) {
                  response.data = {
                    ...response.data as Map<String, dynamic>,
                    'format': 'HYBRID',
                    'price': '1250.50',
                    'price_type': 'PAID',
                  };
                }
                handler.next(response);
              },
            ),
          ),
        ),
        child: const DvizzhApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.bookmark_border));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('создать движ'));
    await tester.pumpAndSettle();
    final cover = tester.getSize(find.byType(EventHeroCover));
    expect(cover.width, greaterThan(cover.height));
    expect(find.text('Весь день'), findsNothing);
    expect(find.textContaining('Часовой пояс:'), findsNothing);
    expect(find.text('Формат'), findsNothing);
    expect(find.text('Тип участия'), findsNothing);
    expect(find.text('Тематики (до пяти)'), findsNothing);
    final format = find.byType(AppSegmentedControl<String>);
    expect(tester.widget<AppSegmentedControl<String>>(format).options.keys, [
      'OFFLINE',
      'ONLINE',
    ]);
    final track = find.descendant(of: format, matching: find.byType(Row));
    expect(tester.getSize(track).width + 8, closeTo(cover.width, .01));
    await tester.tap(find.text('Онлайн'));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(AppTextField, 'Ссылка на трансляцию'),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(AppTextField, 'Адрес или заведение'),
      findsNothing,
    );
    await tester.tap(find.text('Очное'));
    await tester.pumpAndSettle();
    expect(find.text('Ссылка на регистрацию'), findsNothing);
    final start = tester.getRect(find.widgetWithText(ListTile, 'с'));
    final endField = find.widgetWithText(ListTile, 'до');
    final end = tester.getRect(endField);
    expect(start.top, end.top);
    expect(start.bottom, end.bottom);
    expect(start.right, lessThan(end.left));
    await tester.ensureVisible(endField);
    await tester.pumpAndSettle();
    await tester.tap(endField);
    await tester.pumpAndSettle();
    final picker = find.byType(DatePickerDialog);
    final ok = MaterialLocalizations.of(tester.element(picker)).okButtonLabel;
    await tester.tap(find.text(ok));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tester.tap(find.text(ok));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Убрать окончание'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: endField, matching: find.text('Не указано')),
      findsOneWidget,
    );
    expect(find.byTooltip('Загрузить обложку'), findsOneWidget);
    expect(find.text('Загрузить обложку'), findsNothing);
    expect(find.text('Досуг'), findsOneWidget);
    expect(find.text('Общение'), findsOneWidget);
    final tag = find.widgetWithText(FilterChip, 'Культура');
    FilterChip chip() => tester.widget<FilterChip>(tag);
    await tester.ensureVisible(tag);
    await tester.pumpAndSettle();
    expect(chip().selected, isFalse);
    expect(chip().backgroundColor, Colors.transparent);
    expect(chip().side?.color, const Color(0xFF7166C1));
    await tester.tap(tag);
    await tester.pumpAndSettle();
    expect(chip().selected, isTrue);
    expect(chip().selectedColor, isNot(Colors.transparent));
    expect(chip().side, BorderSide.none);
    expect(chip().showCheckmark, isFalse);
    const title = 'Демо-встреча на набережной';
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Название события'),
      title,
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Адрес или заведение'),
      'Дворцовая площадь',
    );
    final participationControl = find.byType(
      AppSegmentedControl<ParticipationType>,
    );
    final participationOptions = tester
        .widget<AppSegmentedControl<ParticipationType>>(participationControl);
    expect(participationOptions.options.keys, [
      ParticipationType.open,
      ParticipationType.request,
      ParticipationType.friends,
    ]);
    await tester.ensureVisible(participationControl);
    await tester.pumpAndSettle();
    expect(find.text('Любой может присоединиться сразу.'), findsOneWidget);
    await tester.tap(find.text('Для друзей'));
    await tester.pumpAndSettle();
    expect(
      find.text('Друзья организатора могут присоединиться сразу.'),
      findsOneWidget,
    );
    final price = find.widgetWithText(TextFormField, 'Цена');
    expect(price, findsNothing);
    final save = find.text('Сохранить черновик');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Черновик'), findsOneWidget);
    final detail = find.byType(EventDetailScreen);
    final container = ProviderScope.containerOf(tester.element(detail));
    final id = tester.widget<EventDetailScreen>(detail).id;
    final draft = await container.read(eventDetailProvider(id).future);
    expect(draft.timezone, 'Europe/Moscow');
    expect(draft.allDay, isFalse);
    expect(draft.endsAt, isNull);
    expect(num.parse(draft.price), 0);
    expect(draft.priceType, 'FREE');
    expect(draft.participationType, ParticipationType.friends);
    const participationHint = 'Друзья организатора могут присоединиться сразу.';
    expect(find.text('Для друзей'), findsOneWidget);
    expect(find.text(participationHint), findsNothing);
    expect(find.byTooltip(participationHint), findsOneWidget);
    expect(find.text('Бесплатно'), findsNothing);
    expect(find.text(draft.price), findsNothing);
    expect(find.text('Открыть черновик'), findsNothing);
    legacyEventId = id;
    container.invalidate(eventDetailProvider(id));
    await tester.pumpAndSettle();
    expect(find.text('1250.50'), findsOneWidget);
    await tester.tap(find.byTooltip('Открыть черновик'));
    await tester.pumpAndSettle();
    expect(tester.widget<AppSegmentedControl<String>>(format).value, isNull);
    expect(
      find.text('Выберите очный или онлайн-формат для сохранения.'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Очное'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Очное'));
    await tester.pumpAndSettle();
    legacyEventId = null;
    expect(price, findsNothing);
    final publish = find.text('Опубликовать');
    await tester.ensureVisible(publish);
    await tester.pumpAndSettle();
    await tester.tap(publish);
    await tester.pumpAndSettle();
    expect(find.text('Черновик'), findsNothing);
    expect(find.text(title), findsOneWidget);
    expect(find.text('1250.50'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.explore_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Движи рядом'));
    await tester.pumpAndSettle();
    expect(find.text(title), findsNothing);
  });

  testWidgets('Participation details appear only on tap', (tester) async {
    final server = MockServer();
    server.events['event-1']!['participation_type'] = 'OPEN';
    final container = await _signedIn(
      tester,
      createApiTestContainer(
        adapter: MockApiAdapter(server: server),
        location: _TestLocation(authorized: false),
      ),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const DvizzhApp()),
    );
    await tester.pumpAndSettle();
    container.read(appRouterProvider).push('/events/event-1');
    await tester.pumpAndSettle();
    final name = find.text('Открытое');
    final details = find.text('Любой может присоединиться сразу.');
    await tester.ensureVisible(name);
    await tester.pumpAndSettle();
    expect(details, findsNothing);
    await tester.tap(name);
    await tester.pumpAndSettle();
    expect(details, findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(details, findsNothing);
  });

  testWidgets(
    'Addresses prefer a shared recent map fix over the profile city',
    (tester) async {
      final location = _TestLocation();
      final queries = <String>[];
      final server = MockServer();
      (server.events['event-1']!['location'] as Map)['address_line'] =
          'Россия, Санкт-Петербург, Дворцовая площадь';
      final container = await _signedIn(
        tester,
        createApiTestContainer(
          adapter: MockApiAdapter(server: server),
          location: location,
          interceptor: InterceptorsWrapper(
            onResponse: (response, handler) {
              if (response.realUri.path == '/api/maps/geocode') {
                queries.add(
                  response.requestOptions.queryParameters['query'] as String,
                );
                response.data = {
                  ...response.data as Map<String, dynamic>,
                  'city': 'Москва',
                };
              }
              handler.next(response);
            },
          ),
        ),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const DvizzhApp(),
        ),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        location.emit((latitude: 55.751, longitude: 37.621));
        await tester.pumpAndSettle();
        container.read(appRouterProvider).push('/events/event-1');
        await tester.pumpAndSettle();
        expect(find.text('Санкт-Петербург, Дворцовая площадь'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      expect(queries, ['37.62,55.75']);
      expect(location.accessCalls, 0);
    },
  );

  testWidgets(
    'A past place opens just its occurrence and restores map filters',
    (tester) async {
      final server = MockServer();
      final event = server.events['event-1']!;
      const fullAddress = 'Россия, Санкт-Петербург, Дворцовая площадь';
      (event['location'] as Map)['address_line'] = fullAddress;
      event['starts_at'] = '2020-04-04T10:00:00Z';
      event['ends_at'] = '2020-04-04T11:00:00Z';
      final container = await _signedIn(
        tester,
        createApiTestContainer(
          adapter: MockApiAdapter(server: server),
          location: _TestLocation(authorized: false),
        ),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const DvizzhApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip(event['title'] as String), findsNothing);
      await _searchMap(tester, 'настольных');
      container.read(appRouterProvider).push('/events/event-1');
      await tester.pumpAndSettle();
      final address = find.byKey(const ValueKey('event-place'));
      await tester.ensureVisible(address);
      await tester.pumpAndSettle();
      final route = find.byTooltip('Открыть в картах');
      expect(route, findsOneWidget);
      expect(tester.getSize(address).height, tester.getSize(route).height);
      expect(
        find.descendant(of: address, matching: find.text('Дворцовая площадь')),
        findsOneWidget,
      );
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.longPress(address);
      await tester.pumpAndSettle();
      expect(copied, fullAddress);
      expect(find.byType(EventDetailScreen), findsOneWidget);
      await tester.tap(address);
      await tester.pumpAndSettle();
      final map = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!;
      expect(map.camera.zoom, closeTo(16, .01));
      expect(map.camera.center.latitude, closeTo(59.94, .00001));
      expect(map.camera.center.longitude, closeTo(30.31, .00001));
      final marker = tester.widget<MapMarkerIcon>(find.byType(MapMarkerIcon));
      expect(marker.appearance.isPast, isTrue);
      expect(find.byTooltip('Вернуть обычную карту'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(container.read(discoveryOptionsProvider).focus, isNull);
      expect(container.read(discoveryOptionsProvider).query.text, 'настольных');
      expect(find.byTooltip(event['title'] as String), findsNothing);
    },
  );

  testWidgets('Participation shows up in the personal list and calendar', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    const title = 'Городская прогулка по набережным';
    await _openMapEvent(tester, title);
    final participate = find.text('Участвовать');
    await tester.scrollUntilVisible(participate, 150);
    await tester.pumpAndSettle();
    await tester.tap(participate);
    await tester.pumpAndSettle();
    expect(find.text('Участие подтверждено'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.bookmark_border));
    await tester.pumpAndSettle();
    final tabs = find.byType(AppSegmentedControl<PersonalEventList>);
    final pages = find.byType(TabBarView);
    final bubble = find.descendant(
      of: tabs,
      matching: find.byType(AnimatedPositioned),
    );
    PersonalEventList? selection() =>
        tester.widget<AppSegmentedControl<PersonalEventList>>(tabs).value;
    final savedWidth = tester.getSize(bubble).width;
    expect(selection(), PersonalEventList.favorites);

    final origin = tester.getCenter(bubble).dx;
    final swipeDistance = tester.getSize(pages).width;
    final cancelledSwipe = await tester.startGesture(tester.getCenter(pages));
    await cancelledSwipe.moveBy(const Offset(-24, 0));
    await cancelledSwipe.moveBy(Offset(-swipeDistance * .3, 0));
    await tester.pump();
    expect(selection(), PersonalEventList.favorites);
    final partialCenter = tester.getCenter(bubble).dx;
    final partialWidth = tester.getSize(bubble).width;
    expect(partialCenter, greaterThan(origin));
    expect(partialWidth, lessThan(savedWidth));
    await cancelledSwipe.cancel();
    await tester.pumpAndSettle();
    expect(tester.getCenter(bubble).dx, closeTo(origin, .01));
    expect(tester.getSize(bubble).width, closeTo(savedWidth, .01));

    final swipe = await tester.startGesture(tester.getCenter(pages));
    await swipe.moveBy(const Offset(-24, 0));
    await swipe.moveBy(Offset(-swipeDistance * .7, 0));
    await tester.pump();
    expect(selection(), PersonalEventList.favorites);
    expect(tester.getCenter(bubble).dx, greaterThan(partialCenter));
    expect(tester.getSize(bubble).width, lessThan(partialWidth));
    await swipe.up();
    await tester.pumpAndSettle();
    expect(selection(), PersonalEventList.participating);
    expect(tester.getSize(bubble).width, lessThan(savedWidth));
    expect(find.text(title).hitTestable(), findsOneWidget);

    final start = tester.getCenter(find.text('Участвую'));
    final end = tester.getCenter(find.text('Заявки'));
    final drag = await tester.startGesture(start);
    await drag.moveTo(end);
    await tester.pumpAndSettle();
    expect(selection(), PersonalEventList.participating);
    expect(tester.getCenter(bubble).dx, greaterThan(start.dx));
    await drag.up();
    await tester.pumpAndSettle();
    expect(selection(), PersonalEventList.requested);
    expect(find.text('Здесь пока нет событий.').hitTestable(), findsOneWidget);

    await tester.tap(find.text('Участвую'));
    await tester.pumpAndSettle();
    expect(selection(), PersonalEventList.participating);
    expect(find.text(title).hitTestable(), findsOneWidget);
    await tester.tap(find.byIcon(Icons.calendar_today_outlined));
    await tester.pumpAndSettle();
    final next = find.byKey(const ValueKey('calendar-next-event'));
    if (next.evaluate().isNotEmpty) {
      await tester.ensureVisible(next);
      await tester.tap(next);
    }
    await tester.pumpAndSettle();
    expect(find.text(title), findsOneWidget);
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(find.byType(EventDetailScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CalendarGrid), const Offset(0, 160));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Следующий месяц'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сегодня'));
    await tester.pumpAndSettle();
    final calendar = tester.widget<CalendarGrid>(find.byType(CalendarGrid));
    expect(calendar.selected, calendar.today);
    expect(find.byTooltip('Следующий месяц'), findsOneWidget);
  });

  testWidgets(
    'Holding a personal tab can set the default for the next launch',
    (tester) async {
      Future<void> launchAndSignIn() async {
        await _pumpApp(tester);
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.bookmark_border));
        await tester.pumpAndSettle();
      }

      final tabs = find.byType(AppSegmentedControl<PersonalEventList>);
      PersonalEventList? selection() =>
          tester.widget<AppSegmentedControl<PersonalEventList>>(tabs).value;
      final action = find.text('Открывать по умолчанию');

      await launchAndSignIn();
      expect(selection(), PersonalEventList.favorites);
      await tester.longPress(find.text('Избранное'));
      await tester.pumpAndSettle();
      expect(action, findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Участвую'));
      await tester.pumpAndSettle();
      expect(action, findsOneWidget);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(selection(), PersonalEventList.favorites);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await launchAndSignIn();
      expect(selection(), PersonalEventList.participating);
    },
  );

  testWidgets('Map rows reveal extra lines and grow together at full height', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    // The short title must fit even when a fixture crosses New Year (dd.mm.yyyy).
    tester.view.physicalSize = const Size(440, 760);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Движи рядом'));
    await tester.pumpAndSettle();

    final longRow = find.byKey(const ValueKey('occurrence-1'));
    final shortRow = find.byKey(const ValueKey('occurrence-3'));
    final title = find.text('Городская прогулка по набережным');
    final date = find.descendant(
      of: longRow,
      matching: find.textContaining(RegExp(r'^\d{2}\.\d{2}(?:\.\d{4})?$')),
    );
    final description = find.descendant(
      of: longRow,
      matching: find.textContaining('Встречаемся'),
    );
    final cover = find.descendant(
      of: longRow,
      matching: find.byType(ClipRRect),
    );
    final compactHeight = tester.getSize(longRow).height;
    final rowWidget = tester.widget(longRow);
    final artworkWidget = tester.widget(cover);
    final list = find.descendant(
      of: find.byType(EventMapList),
      matching: find.byType(SliverFixedExtentList),
    );
    final delegate = tester.widget<SliverFixedExtentList>(list).delegate;
    final compactDateOffset =
        tester.getTopLeft(date).dy - tester.getTopLeft(longRow).dy;
    final compactCover = tester.getSize(cover).width;
    expect(tester.widget<Text>(title).maxLines, 1);
    expect(tester.widget<Text>(title).overflow, TextOverflow.ellipsis);
    expect(tester.widget<Text>(description).maxLines, 1);
    expect(tester.widget<Text>(description).overflow, TextOverflow.ellipsis);
    expect(
      find.descendant(of: longRow, matching: find.byIcon(Icons.chevron_right)),
      findsNothing,
    );

    await tester.tap(find.byTooltip('Поиск событий'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    expect(tester.getSize(longRow).height, greaterThan(compactHeight));
    expect(tester.getSize(cover).width, greaterThan(compactCover));
    final inFlightHeight = tester.getSize(longRow).height;
    final textWidth = tester.getSize(description).width;
    final movingTitle = tester.widget(title);
    final movingDescription = tester.widget(description);
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.getSize(longRow).height, greaterThan(inFlightHeight));
    expect(tester.getSize(description).width, closeTo(textWidth, .001));
    expect(tester.widget(title), same(movingTitle));
    expect(tester.widget(description), same(movingDescription));
    expect(tester.widget<SliverFixedExtentList>(list).delegate, same(delegate));
    expect(tester.widget(longRow), same(rowWidget));
    expect(tester.widget(cover), same(artworkWidget));
    await tester.pumpAndSettle();

    expect(tester.getSize(longRow).height, greaterThan(inFlightHeight));
    expect(tester.getSize(longRow).height, tester.getSize(shortRow).height);
    expect(tester.widget<Text>(title).maxLines, 2);
    expect(tester.widget<Text>(description).maxLines, 2);
    expect(
      tester.getTopLeft(date).dy - tester.getTopLeft(longRow).dy,
      greaterThan(compactDateOffset + 10),
    );
    expect(tester.widget<Text>(find.text('Книжный клуб')).maxLines, 1);
    expect(
      tester
          .widget<Text>(
            find.descendant(
              of: shortRow,
              matching: find.textContaining('Встречаемся'),
            ),
          )
          .maxLines,
      3,
    );
  });

  testWidgets('Map list shows the event cover and a fallback without one', (
    tester,
  ) async {
    final provider = mapCoverMediaProvider('/api/media/demo/content');
    final mediaContainer = createApiTestContainer();
    final bytes = await tester.runAsync(
      () => mediaContainer.read(provider.future),
    );
    expect(bytes, isNotNull);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: await _signedIn(tester, createApiTestContainer()),
        child: ProviderScope(
          overrides: [provider.overrideWith((ref) => bytes)],
          child: const DvizzhApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Поиск событий'));
    await tester.pumpAndSettle();

    Finder row(String title) => find
        .ancestor(
          of: find.text(title).hitTestable(),
          matching: find.byType(InkWell),
        )
        .first;
    final withCover = row('Вечер настольных игр');
    final cover = find.descendant(of: withCover, matching: find.byType(Image));
    expect(cover, findsOneWidget);
    expect(tester.widget<Image>(cover).fit, BoxFit.cover);
    expect(
      find.descendant(
        of: row('Городская прогулка по набережным'),
        matching: find.byIcon(Icons.place_outlined),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'Dragging the filters down follows the finger and applies on release',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pumpApp(tester);
      await tester.pumpAndSettle();
      await _searchMap(tester, 'настольных');
      final toolbar = find.byType(DiscoveryToolbar);
      final options = ProviderScope.containerOf(tester.element(toolbar));
      final filters = find.byTooltip('Фильтры');
      await tester.tap(filters);
      await tester.pumpAndSettle();

      final sheet = find.byType(EventFiltersSheet);
      expect(
        find.descendant(of: sheet, matching: find.byType(TextField)),
        findsNothing,
      );
      final fields = find.byType(DropdownButtonFormField<String>);
      expect(fields, findsNWidgets(2));
      expect(
        tester.getRect(fields.at(0)).bottom,
        lessThan(tester.getRect(fields.at(1)).top),
      );
      expect(find.text('Бесплатно'), findsNothing);
      await tester.ensureVisible(find.text('Есть места'));
      await tester.tap(find.text('Есть места'));
      await tester.pumpAndSettle();
      final resting = tester.getRect(sheet);
      final handle = resting.topCenter + const Offset(0, 20);
      final drag = await tester.startGesture(handle);
      await drag.moveBy(const Offset(0, 30));
      await drag.moveBy(const Offset(0, 95));
      await tester.pump();
      final pulled = tester.getRect(sheet).top;
      expect(pulled, greaterThan(resting.top + 60));

      await drag.moveBy(const Offset(0, -55));
      await tester.pump();
      expect(tester.getRect(sheet).top, inExclusiveRange(resting.top, pulled));
      expect(
        options.read(discoveryOptionsProvider).query.availableOnly,
        isFalse,
      );

      await drag.moveBy(Offset(0, resting.height * .6));
      await tester.pump();
      expect(sheet, findsOneWidget);
      await drag.up();
      await tester.pumpAndSettle();

      expect(sheet, findsNothing);
      expect(
        options.read(discoveryOptionsProvider).query.availableOnly,
        isTrue,
      );
      expect(
        tester.widget<TextField>(_toolbarSearchField).controller!.text,
        'настольных',
      );

      await tester.tap(filters);
      await tester.pumpAndSettle();
      final reset = find.text('Сбросить фильтры');
      await tester.scrollUntilVisible(
        reset,
        120,
        scrollable: find.descendant(
          of: sheet,
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(
        options.read(discoveryOptionsProvider).query.availableOnly,
        isFalse,
      );
      expect(options.read(discoveryOptionsProvider).query.text, 'настольных');
    },
  );

  testWidgets('Search filters the map and its expandable event list', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    await _searchMap(tester, 'настольных');
    final header = find.text('Движи рядом');
    final grip = find
        .ancestor(of: header, matching: find.byType(InkWell))
        .first;
    final map = find.byType(TestEventMap);
    final mapBounds = tester.getRect(map);
    final compactWidth = tester.getSize(grip).width;
    expect(tester.getCenter(header), tester.getCenter(grip));
    await tester.drag(header, const Offset(0, -135));
    await tester.pumpAndSettle();
    expect(tester.getSize(grip).width, greaterThan(compactWidth));
    expect(tester.getCenter(header), tester.getCenter(grip));
    expect(find.text('На карте'), findsNothing);
    expect(find.text('Все события'), findsNothing);
    expect(tester.getRect(map), mapBounds);
    expect(find.text('Вечер настольных игр').hitTestable(), findsOneWidget);
    expect(find.text('Городская прогулка по набережным'), findsNothing);
    expect(find.byTooltip('Вечер настольных игр'), findsOneWidget);
    final surface = tester.widget<TestEventMap>(map).surface;
    final event = surface.markers.singleWhere(
      (marker) => marker.eventId == 'event-2',
    );
    expect(surface.markerStyles[event.id]?.imageUrl, '/api/media/demo/content');
    expect(surface.markerStyles[event.id]?.borderColor, '#357A52');
    expect(find.byTooltip('Городская прогулка по набережным'), findsNothing);
    await tester.drag(header, const Offset(0, 180));
    await tester.pumpAndSettle();
    expect(tester.getSize(grip).width, closeTo(compactWidth, .01));
    expect(tester.getRect(map), mapBounds);

    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(tester.getSize(grip).width, greaterThan(compactWidth));
    await tester.tapAt(mapBounds.topLeft + const Offset(45, 122));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(tester.getSize(grip).width, closeTo(compactWidth, .01));

    await tester.tap(find.byTooltip('Вечер настольных игр'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Событие'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Все события в области'), findsNothing);
    expect(tester.getSize(grip).width, closeTo(compactWidth, .01));
  });

  testWidgets('Signed-in user adds the event to favorites', (tester) async {
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    const title = 'Городская прогулка по набережным';
    await _openMapEvent(tester, title);
    await tester.tap(find.byTooltip('В избранное'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Убрать из избранного'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.bookmark_border));
    await tester.pumpAndSettle();
    expect(find.text('Избранное'), findsOneWidget);
    expect(find.text(title), findsOneWidget);
  });

  testWidgets('Event detail wraps grouped tags with category colors', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const culture = {'id': 'culture', 'name': 'Культура', 'color': '#357A52'};
    const activity = {
      'id': 'activity',
      'name': 'Активность',
      'color': '#7949AB',
    };
    final container = createApiTestContainer(
      interceptor: InterceptorsWrapper(
        onResponse: (response, handler) {
          if (response.requestOptions.path == '/api/events/event-1') {
            final event = response.data as Map<String, dynamic>;
            event['tags'] = const [
              {'id': 'movies', 'name': 'Кино', 'category': culture},
              {
                'id': 'walks',
                'name': 'Городские прогулки',
                'category': activity,
              },
              {'id': 'theatre', 'name': 'Театр', 'category': culture},
            ];
          }
          handler.next(response);
        },
      ),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: await _signedIn(tester, container),
        child: const DvizzhApp(),
      ),
    );
    container.read(appRouterProvider).go('/events/event-1');
    await tester.pumpAndSettle();

    BoxDecoration decorationOf(String label) {
      final badge = find
          .ancestor(of: find.text(label), matching: find.byType(DecoratedBox))
          .first;
      return tester.widget<DecoratedBox>(badge).decoration as BoxDecoration;
    }

    expect(find.text('Культура'), findsNothing);
    expect(find.text('Активность'), findsNothing);
    final first = tester.getTopLeft(find.text('Кино'));
    final second = tester.getTopLeft(find.text('Театр'));
    final third = tester.getTopLeft(find.text('Городские прогулки'));
    expect(first.dx, lessThan(second.dx));
    expect(first.dy, second.dy);
    expect(third.dy, greaterThan(second.dy));
    expect(third.dx, first.dx);
    final movies = decorationOf('Кино');
    final theatre = decorationOf('Театр');
    final walks = decorationOf('Городские прогулки');
    expect((movies.border! as Border).top.color, const Color(0xFF357A52));
    expect((theatre.border! as Border).top.color, const Color(0xFF357A52));
    expect((walks.border! as Border).top.color, const Color(0xFF7949AB));
    expect(movies.color, theatre.color);
    expect(movies.color, isNot(walks.color));
  });

  testWidgets('Opening event details preserves the map and its preview', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 760);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    const title = 'Городская прогулка по набережным';
    await _openMapEvent(tester, title);
    final card = find.text(title);
    expect(find.text('Событие'), findsOneWidget);
    expect(card, findsOneWidget);
    final hero = tester.getRect(find.byType(EventHeroCover));
    final summary = find
        .ancestor(
          of: find.byType(EventHeroCover),
          matching: find.byType(Material),
        )
        .first;
    expect(hero.width, tester.getSize(summary).width);
    expect(hero.bottom, lessThan(tester.getTopLeft(card).dy));
    expect(find.byTooltip('Редактировать событие'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(card, findsOneWidget);
    expect(find.byType(FloatingListPanel), findsOneWidget);
  });

  testWidgets(
    'Back collapses both open list positions before offering to exit',
    (tester) async {
      await _pumpApp(tester);
      await tester.pumpAndSettle();
      final surface = find.byKey(const ValueKey('floating-list-surface'));
      final initial = tester.getRect(surface);
      final exitHint = find.text('Нажмите ещё раз, чтобы выйти');

      await tester.tap(find.text('Движи рядом'));
      await tester.pumpAndSettle();
      final preview = tester.getRect(surface);
      expect(preview.height, greaterThan(initial.height));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.getRect(surface), initial);
      expect(exitHint, findsNothing);

      final panel = find.byType(FloatingListPanel);
      tester
          .widget<FloatingListPanel>(panel)
          .controller
          .showFull(tester.element(panel));
      await tester.pumpAndSettle();
      expect(
        tester.widget<DiscoveryToolbar>(find.byType(DiscoveryToolbar)).docked,
        isTrue,
      );
      expect(tester.getRect(surface).height, greaterThan(preview.height));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.getRect(surface), initial);
      expect(exitHint, findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(exitHint, findsOneWidget);
    },
  );

  for (final keyboardVisible in [false, true]) {
    testWidgets('Back collapses focused search (keyboard: $keyboardVisible)', (
      tester,
    ) async {
      await _pumpApp(tester);
      await tester.pumpAndSettle();
      final toolbar = find.byType(DiscoveryToolbar);
      final search = find.descendant(
        of: toolbar,
        matching: find.byType(TextField),
      );
      final surface = find.byKey(const ValueKey('floating-list-surface'));
      final compact = tester.getSize(surface);
      final map = find.byType(FlutterMap);
      final mapBounds = tester.getRect(map);
      final camera = tester.widget<FlutterMap>(map).mapController!;
      final center = camera.camera.center;
      final zoom = camera.camera.zoom;

      await tester.tap(search);
      await tester.pumpAndSettle();
      expect(tester.widget<DiscoveryToolbar>(toolbar).docked, isTrue);
      await tester.enterText(search, 'настольных');

      if (keyboardVisible) {
        addTearDown(tester.view.resetViewInsets);
        const keyboardHeight = 220.0;
        tester.view.viewInsets = FakeViewPadding(
          bottom: keyboardHeight * tester.view.devicePixelRatio,
        );
        await tester.pumpAndSettle();

        expect(tester.getRect(map), mapBounds);
        expect(camera.camera.center, center);
        expect(camera.camera.zoom, zoom);
        expect(
          tester.getRect(surface).bottom,
          closeTo(mapBounds.bottom - keyboardHeight, .01),
        );

        tester.view.resetViewInsets();
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();

      expect(tester.getSize(surface), compact);
      expect(tester.getRect(map), mapBounds);
      expect(camera.camera.center, center);
      expect(camera.camera.zoom, zoom);
      expect(tester.widget<TextField>(search).focusNode!.hasFocus, isFalse);
      expect(tester.widget<TextField>(search).controller!.text, 'настольных');
      expect(find.text('Нажмите ещё раз, чтобы выйти'), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Нажмите ещё раз, чтобы выйти'), findsOneWidget);
    });
  }

  testWidgets('Location button slides out and back with the search toolbar', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    final toolbar = find.byType(DiscoveryToolbar);
    final location = find.byTooltip('Рядом со мной');
    final search = find.descendant(
      of: toolbar,
      matching: find.byType(TextField),
    );
    double distanceFromEdge() =>
        tester.getRect(toolbar).right - tester.getCenter(location).dx;

    final compactDistance = distanceFromEdge();
    final compactSearchWidth = tester.getSize(search).width;
    expect(location.hitTestable(), findsOneWidget);

    await tester.tap(search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final expandingDistance = distanceFromEdge();
    final expandingSearchWidth = tester.getSize(search).width;
    expect(expandingDistance, lessThan(compactDistance));
    expect(expandingSearchWidth, greaterThan(compactSearchWidth));

    await tester.pumpAndSettle();
    final fullDistance = distanceFromEdge();
    expect(fullDistance, lessThan(expandingDistance));
    expect(fullDistance, isNegative);
    expect(location.hitTestable(), findsNothing);
    expect(tester.getSize(search).width, greaterThan(expandingSearchWidth));

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 35));
    expect(distanceFromEdge(), inExclusiveRange(fullDistance, compactDistance));
    await tester.pumpAndSettle();
    expect(distanceFromEdge(), closeTo(compactDistance, .01));
    expect(tester.getSize(search).width, closeTo(compactSearchWidth, .01));
    expect(location.hitTestable(), findsOneWidget);
  });

  testWidgets('The panel has three positions and docks into live search', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    final surface = find.byKey(const ValueKey('floating-list-surface'));
    final toolbar = find.byType(DiscoveryToolbar);
    final header = find.text('Движи рядом');
    final map = tester.getRect(find.byType(TestEventMap));
    final compact = tester.getRect(surface);
    final menuFinder = find.byType(AppSegmentedControl<int>);
    final menuColor = Theme.of(tester.element(menuFinder))
        .colorScheme
        .surfaceContainer;
    final menuTrack = find.descendant(
      of: menuFinder,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).color == menuColor,
      ),
    );
    double menuRadius() =>
        (tester.widget<DecoratedBox>(menuTrack).decoration as BoxDecoration)
            .borderRadius!
            .resolve(TextDirection.ltr)
            .topLeft
            .x;
    final floatingRadius = menuRadius();
    final floatingMenu = tester.getRect(menuFinder);
    expect(floatingRadius, greaterThan(0));
    expect(floatingMenu.width, closeTo(map.width - 24, .01));
    expect(floatingMenu.width, greaterThan(compact.width));
    expect(compact.height, closeTo(FloatingListPanel.headerHeight, .01));

    await tester.tap(header);
    await tester.pumpAndSettle();
    final preview = tester.getRect(surface);
    expect(
      preview.height,
      closeTo(
        FloatingListPanel.headerHeight +
            2.5 * EventMapList.rowHeightOf(tester.element(header)),
        .01,
      ),
    );
    expect(preview.width, greaterThan(compact.width));
    expect(tester.getRect(menuFinder), floatingMenu);
    expect(preview.bottom, compact.bottom);
    expect(menuRadius(), closeTo(floatingRadius, .01));

    final search = find.descendant(
      of: toolbar,
      matching: find.byType(TextField),
    );
    expect(
      find.descendant(of: toolbar, matching: find.text('Афиша')),
      findsNothing,
    );
    expect(
      find.descendant(of: toolbar, matching: find.byTooltip('Уведомления')),
      findsNothing,
    );
    expect(search, findsOneWidget);
    final toolbarBackground = find
        .descendant(of: toolbar, matching: find.byType(Material))
        .first;
    final restingToolbar = tester.getRect(toolbar);
    expect(tester.widget<Material>(toolbarBackground).color?.a, 1);
    expect(tester.widget<Material>(toolbarBackground).elevation, 3);
    final systemBars = find
        .ancestor(
          of: toolbar,
          matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
        )
        .first;
    final systemStyle = tester
        .widget<AnnotatedRegion<SystemUiOverlayStyle>>(systemBars)
        .value;
    expect(systemStyle.statusBarColor, Colors.transparent);
    expect(systemStyle.systemStatusBarContrastEnforced, isFalse);
    final restingSearch = tester.getCenter(search);
    final travel = preview.top - restingToolbar.bottom;
    final drag = await tester.startGesture(tester.getCenter(header));
    await drag.moveBy(const Offset(0, -24));
    await drag.moveBy(Offset(0, -travel * .80));
    await tester.pump();
    expect(tester.getSize(toolbar).width, greaterThan(restingToolbar.width));
    expect(tester.getSize(toolbar).width, lessThan(map.width));
    expect(
      tester.getSize(menuFinder).width,
      closeTo(tester.getSize(surface).width, .01),
    );
    expect(tester.getCenter(search).dy, restingSearch.dy);
    expect(menuRadius(), inExclusiveRange(0, floatingRadius));

    await drag.moveBy(Offset(0, -travel * .35));
    await drag.up();
    await tester.pumpAndSettle();
    final full = tester.getRect(surface);
    expect(full.width, closeTo(map.width, .01));
    final menu = tester.getRect(menuFinder);
    expect(menu.left, closeTo(full.left, .01));
    expect(menu.right, closeTo(full.right, .01));
    expect(full.bottom, closeTo(menu.top, .01));
    expect(map.bottom, greaterThan(menu.bottom));
    expect(tester.getRect(menuTrack).width, closeTo(map.width, .01));
    expect(menuRadius(), 0);
    expect(full.top, closeTo(tester.getRect(toolbar).bottom, .01));
    expect(tester.getRect(toolbar).left, closeTo(map.left, .01));
    expect(tester.getRect(toolbar).right, closeTo(map.right, .01));
    expect(tester.widget<Material>(toolbarBackground).color?.a, 1);
    expect(search, findsOneWidget);

    await tester.enterText(search, 'настольных');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Вечер настольных игр').hitTestable(), findsOneWidget);
    expect(
      find.text('Городская прогулка по набережным').hitTestable(),
      findsNothing,
    );

    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(tester.getRect(surface), compact);
    expect(tester.getRect(menuFinder), floatingMenu);
    expect(menuRadius(), closeTo(floatingRadius, .01));
    expect(search, findsOneWidget);
    expect(tester.getRect(toolbar), restingToolbar);
    final clear = find.byTooltip('Очистить поиск');
    expect(clear, findsOneWidget);
    expect(
      tester.getCenter(clear).dx,
      greaterThan(tester.getCenter(search).dx),
    );
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(clear, findsNothing);
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(tester.getRect(surface), compact);
    expect(tester.getRect(toolbar), restingToolbar);

    await tester.tap(search);
    await tester.pumpAndSettle();
    expect(tester.getRect(surface), full);
    expect(tester.getSize(toolbar).width, closeTo(map.width, .01));
    expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('Map rows follow a pan before the camera settles', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Движи рядом'));
    await tester.pumpAndSettle();
    final list = find.byType(EventMapList);
    final before = tester.widget<EventMapList>(list).entries;
    expect(before, isNotEmpty);

    final options = ProviderScope.containerOf(tester.element(list));
    final settled = options.read(discoveryOptionsProvider).viewport;
    final bounds = tester.getRect(find.byType(TestEventMap));
    final gesture = await tester.startGesture(
      bounds.topLeft + Offset(bounds.width * .80, bounds.height * .28),
    );
    await gesture.moveBy(const Offset(-35, 0));
    await tester.pump();
    await gesture.moveBy(Offset(-bounds.width * .62, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(options.read(discoveryOptionsProvider).viewport, settled);
    expect(tester.widget<EventMapList>(list).entries, isNot(equals(before)));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('Both edges zoom in empty space and commit the final viewport', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    final mapWidget = tester.widget<FlutterMap>(find.byType(FlutterMap));
    final camera = mapWidget.mapController!;
    camera.move(const LatLng(59.94, 31.31), 12);
    await tester.pumpAndSettle();
    final initial = camera.camera;
    final options = ProviderScope.containerOf(
      tester.element(find.byType(DvizzhApp)),
    );
    final bounds = tester.getRect(find.byType(TestEventMap));
    final edge = find.byType(MapEdgeZoom);
    final curve = find.descendant(of: edge, matching: find.byType(CustomPaint));

    final right = await tester.startGesture(
      Offset(bounds.right - 32, bounds.center.dy),
    );
    await right.moveBy(const Offset(-42, -90));
    await tester.pumpAndSettle();
    expect(curve, findsOneWidget);
    expect(camera.camera.zoom, closeTo(initial.zoom + 1, .01));
    expect(camera.camera.center, initial.center);
    expect(options.read(discoveryOptionsProvider).viewport?.zoom, initial.zoom);
    await right.up();
    await tester.pumpAndSettle();
    expect(curve, findsNothing);
    expect(
      options.read(discoveryOptionsProvider).viewport?.zoom,
      closeTo(initial.zoom + 1, .01),
    );

    final left = await tester.startGesture(
      Offset(bounds.left + 32, bounds.center.dy),
    );
    await left.moveBy(const Offset(42, 90));
    await tester.pumpAndSettle();
    expect(curve, findsOneWidget);
    expect(camera.camera.zoom, closeTo(initial.zoom, .01));
    expect(camera.camera.center, initial.center);
    await left.up();
    await tester.pumpAndSettle();
    expect(curve, findsNothing);
    expect(
      options.read(discoveryOptionsProvider).viewport?.zoom,
      closeTo(initial.zoom, .01),
    );
  });

  testWidgets('Edge zoom locks onto the nearest point while zooming in', (
    tester,
  ) async {
    final source = _TestLocation();
    addTearDown(source.positions.close);
    await _pumpApp(tester, location: source);
    await tester.pumpAndSettle();
    await _searchMap(tester, 'настольных');

    final map = find.byType(TestEventMap);
    final controller = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!;
    final point = tester.widget<TestEventMap>(map).surface.markers.single;
    final event = LatLng(point.latitude, point.longitude);
    controller.move(event, 13);
    await tester.pumpAndSettle();

    LatLng atOffset(double offset) {
      final camera = controller.camera;
      return camera.screenOffsetToLatLng(
        camera.nonRotatedSize.center(Offset.zero) + Offset(offset, 0),
      );
    }

    final start = atOffset(-36);
    controller.move(start, 13);
    await tester.pumpAndSettle();
    final nearUser = atOffset(16);
    final fartherUser = atOffset(49);
    void updateUser(LatLng position) => source.emit((
      latitude: position.latitude,
      longitude: position.longitude,
    ));
    updateUser(nearUser);
    await tester.pumpAndSettle();
    final bounds = tester.getRect(map);
    Future<TestGesture> startZoom() =>
        tester.startGesture(Offset(bounds.right - 32, bounds.center.dy));
    void expectCenter(LatLng point) {
      expect(
        controller.camera.center.latitude,
        closeTo(point.latitude, .000001),
      );
      expect(
        controller.camera.center.longitude,
        closeTo(point.longitude, .000001),
      );
    }

    final userZoom = await startZoom();
    await userZoom.moveBy(const Offset(-10, -36));
    await tester.pump();
    expect(controller.camera.center.longitude, greaterThan(start.longitude));
    expect(controller.camera.center.longitude, lessThan(nearUser.longitude));
    updateUser(fartherUser);
    await userZoom.moveBy(const Offset(0, -84));
    await tester.pumpAndSettle();
    expectCenter(nearUser);
    await userZoom.up();
    await tester.pumpAndSettle();
    expectCenter(nearUser);

    controller.move(start, 13);
    await tester.pumpAndSettle();
    final eventZoom = await startZoom();
    await eventZoom.moveBy(const Offset(-10, -120));
    await tester.pumpAndSettle();
    expectCenter(event);
    await eventZoom.up();
    await tester.pumpAndSettle();

    controller.move(start, 13);
    await tester.pumpAndSettle();
    final zoomOut = await startZoom();
    await zoomOut.moveBy(const Offset(-10, 90));
    await tester.pumpAndSettle();
    expectCenter(start);
    expect(controller.camera.zoom, closeTo(12, .001));
    await zoomOut.up();
    await tester.pumpAndSettle();
  });

  for (final (username, shouldHide) in [('demo', true), ('maria', false)]) {
    testWidgets('Drag-release updates map visibility for $username', (
      tester,
    ) async {
      await _pumpApp(tester, username: username);
      await tester.pumpAndSettle();
      await _searchMap(tester, 'набережным');

      const title = 'Городская прогулка по набережным';
      final marker = find.byTooltip(title);
      final peek = find.byType(MapEventPeek);
      final map = find.byType(FlutterMap);
      Future<TestGesture> hold() async {
        final gesture = await tester.startGesture(tester.getCenter(marker));
        await tester.pump(kLongPressTimeout);
        await tester.pumpAndSettle();
        expect(peek, findsOneWidget);
        return gesture;
      }

      final save = await hold();
      final favorite = find.byTooltip('В избранное');
      final dismiss = find.byTooltip('Не нравится');
      expect(
        tester.getCenter(favorite).dy,
        greaterThan(tester.getCenter(map).dy),
      );
      expect(tester.getCenter(dismiss).dy, tester.getCenter(favorite).dy);
      await save.moveTo(tester.getCenter(favorite));
      await tester.pumpAndSettle();
      expect(tester.widget<MapEventPeek>(peek).hovered, MapPeekTarget.favorite);
      expect(find.text('Вход'), findsNothing);
      await save.up();
      await tester.pumpAndSettle();
      expect(marker, findsOneWidget);

      final icon = tester.widget<MapMarkerIcon>(
        find.descendant(of: marker, matching: find.byType(MapMarkerIcon)),
      );
      expect(icon.appearance.badge?.kind, MapMarkerBadgeKind.favorite);

      final hide = await hold();
      expect(find.byTooltip('В избранном'), findsOneWidget);
      await hide.moveTo(tester.getCenter(dismiss));
      await tester.pumpAndSettle();
      expect(tester.widget<MapEventPeek>(peek).hovered, MapPeekTarget.dismiss);
      expect(marker, findsOneWidget);
      await hide.up();
      await tester.pumpAndSettle();
      expect(marker, shouldHide ? findsNothing : findsOneWidget);
      expect(peek, findsNothing);
      if (!shouldHide) {
        final icon = tester.widget<MapMarkerIcon>(
          find.descendant(of: marker, matching: find.byType(MapMarkerIcon)),
        );
        expect(icon.appearance.badge, isNull);
      }

      await tester.tap(find.text('Движи рядом'));
      await tester.pumpAndSettle();
      final list = tester.widget<EventMapList>(find.byType(EventMapList));
      expect(list.entries, hasLength(shouldHide ? 0 : 1));
    });
  }

  testWidgets('A map hold claims the gesture while ordinary drags still pan', (
    tester,
  ) async {
    var holds = 0;
    var pans = 0;
    var hitTests = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MapHoldDetector(
          hitTest: (_) {
            hitTests++;
            return null;
          },
          pointAt: (_) => defaultMapCenter,
          onMarkerHold: (_) => fail('Expected an empty map hold'),
          onMapHold: (_) => holds++,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => pans++,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );

    final draggedHold = await tester.startGesture(const Offset(250, 250));
    await tester.pump(kLongPressTimeout);
    expect(holds, 1);
    await draggedHold.moveBy(const Offset(90, 0));
    await draggedHold.moveBy(const Offset(60, 0));
    await draggedHold.up();
    expect(pans, 0);

    final drag = await tester.startGesture(const Offset(250, 250));
    await drag.moveBy(const Offset(90, 0));
    await tester.pump(kLongPressTimeout);
    await drag.up();
    expect(pans, 1);
    expect(holds, 1);
    await tester.tapAt(const Offset(250, 250));
    expect(hitTests, 1);
  });

  testWidgets('Drag-release on empty map creates a draft at the held point', (
    tester,
  ) async {
    const channel = MethodChannel('flutter_timezone');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => 'Europe/Moscow');
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    final map = find.byType(FlutterMap);
    final controller = tester.widget<FlutterMap>(map).mapController!;
    final original = controller.camera.center;
    final originalZoom = controller.camera.zoom;
    final local = tester.getSize(map).center(const Offset(-180, -95));
    final point = controller.camera.screenOffsetToLatLng(local);
    final touch = tester.getTopLeft(map) + local;
    final create = find.text('Создать движ');
    final pin = find.byKey(const ValueKey('map-creation-pin'));
    final title = find.widgetWithText(AppBar, 'создать движ');

    expect(pin, findsNothing);
    final cancelled = await tester.startGesture(touch);
    await tester.pump(kLongPressTimeout);
    await tester.pumpAndSettle();
    expect(create, findsOneWidget);
    expect(find.byTooltip('В избранное'), findsNothing);
    final tip = Offset(tester.getCenter(pin).dx, tester.getBottomLeft(pin).dy);
    expect((tip - tester.getCenter(map)).distance, lessThan(1));
    await cancelled.moveBy(const Offset(-35, 40));
    await tester.pump(const Duration(milliseconds: 16));
    await cancelled.moveBy(const Offset(-35, 55));
    await cancelled.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(pin, findsOneWidget);
    await tester.pumpAndSettle();
    expect(pin, findsNothing);
    expect(title, findsNothing);
    expect(
      controller.camera.center.latitude,
      closeTo(original.latitude, .000001),
    );
    expect(
      controller.camera.center.longitude,
      closeTo(original.longitude, .000001),
    );

    expect(controller.camera.zoom, closeTo(originalZoom, .001));

    final gesture = await tester.startGesture(touch);
    await tester.pump(kLongPressTimeout);
    await tester.pumpAndSettle();
    expect(tester.getCenter(create).dy, lessThan(tester.getCenter(map).dy));
    await gesture.moveTo(tester.getCenter(create));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(pin).dy, closeTo(tip.dy, 1));
    expect(title, findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(title, findsOneWidget);

    final place = find.widgetWithText(TextFormField, 'Адрес или заведение');
    const label = 'Санкт-Петербург, Невский проспект, 28';
    expect(tester.widget<TextFormField>(place).controller!.text, label);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Название события'),
      'Встреча в выбранной точке',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final save = find.text('Сохранить черновик');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save.hitTestable());
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(EventDetailScreen)),
    );
    final eventId = tester
        .widget<EventDetailScreen>(find.byType(EventDetailScreen))
        .id;
    final draft = await container.read(eventDetailProvider(eventId).future);
    expect(draft.place?.latitude, closeTo(point.latitude, .000001));
    expect(draft.place?.longitude, closeTo(point.longitude, .000001));
    expect(draft.place?.address, label);

    await tester.tap(find.byTooltip('Открыть черновик'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(place).controller!.text, label);
  });

  testWidgets('A slow map lookup leaves a manually entered address intact', (
    tester,
  ) async {
    const channel = MethodChannel('flutter_timezone');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => 'Europe/Moscow');
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final releaseResponse = Completer<void>();
    final queries = <Object?>[];
    final container = createApiTestContainer(
      interceptor: InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.path == '/api/maps/geocode') {
            queries.add(options.queryParameters['query']);
            await releaseResponse.future;
          }
          handler.next(options);
        },
      ),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: await _signedIn(tester, container),
        child: const DvizzhApp(),
      ),
    );
    await tester.pumpAndSettle();
    container.read(appRouterProvider).go('/events/new?lat=59.941&lng=30.312');
    await tester.pumpAndSettle();

    final place = find.widgetWithText(TextFormField, 'Адрес или заведение');
    expect(queries, ['30.312,59.941']);
    expect(find.text('Определяем адрес…'), findsOneWidget);
    expect(tester.widget<TextFormField>(place).controller!.text, isEmpty);
    await tester.enterText(place, 'Улица Маяковского, 10');
    releaseResponse.complete();
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextFormField>(place).controller!.text,
      'Улица Маяковского, 10',
    );
    expect(find.text('Определяем адрес…'), findsNothing);
  });

  testWidgets('Holding a scrolled map row restores the camera and the list', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 370));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    final list = find.byKey(const ValueKey('floating-list-surface'));
    final compact = tester.getSize(list).height;
    final panel = find.byType(FloatingListPanel);
    tester
        .widget<FloatingListPanel>(panel)
        .controller
        .showFull(tester.element(panel));
    await tester.pumpAndSettle();

    final scroll = find.descendant(
      of: panel,
      matching: find.byType(CustomScrollView),
    );
    final position = tester
        .widget<CustomScrollView>(scroll)
        .controller!
        .position;
    expect(position.maxScrollExtent, greaterThan(0));
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    final scrolled = position.pixels;
    final expanded = tester.getRect(list);
    final entries = tester
        .widget<EventMapList>(find.byType(EventMapList))
        .entries;
    final event = entries.lastWhere(
      (event) => find
          .byKey(ValueKey(event.occurrenceId))
          .hitTestable()
          .evaluate()
          .isNotEmpty,
    );
    final row = find.byKey(ValueKey(event.occurrenceId));
    final oldRow = tester.getRect(row);
    final map = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!;
    final original = map.camera;

    final gesture = await tester.startGesture(tester.getCenter(row));
    await tester.pump(kLongPressTimeout);
    await tester.pumpAndSettle();
    final peek = tester.widget<MapEventPeek>(find.byType(MapEventPeek));
    expect((peek.preview as HeldMapEvent).id, event.id);
    expect(
      map.camera.center.latitude,
      closeTo(event.place!.latitude!, .000001),
    );
    expect(
      map.camera.center.longitude,
      closeTo(event.place!.longitude!, .000001),
    );
    expect(map.camera.zoom, closeTo(16, .001));
    expect(tester.getSize(list).height, closeTo(compact, .01));

    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(MapEventPeek), findsNothing);
    expect(
      map.camera.center.latitude,
      closeTo(original.center.latitude, .000001),
    );
    expect(
      map.camera.center.longitude,
      closeTo(original.center.longitude, .000001),
    );
    expect(map.camera.zoom, closeTo(original.zoom, .001));
    expect(tester.getRect(list), expanded);
    expect(position.pixels, closeTo(scrolled, .01));
    expect(tester.getRect(row), oldRow);
  });

  testWidgets('A marker hold focuses the camera and restores the list', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    await _searchMap(tester, 'настольных');

    final map = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!;
    final beforePan = map.camera;
    map.move(
      beforePan.screenOffsetToLatLng(
        beforePan.nonRotatedSize.center(Offset.zero) + const Offset(0, 100),
      ),
      beforePan.zoom,
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    final original = map.camera;
    final options = ProviderScope.containerOf(
      tester.element(find.byType(DvizzhApp)),
    );
    final originalViewport = options.read(discoveryOptionsProvider).viewport;
    final mapView = tester.widget<TestEventMap>(find.byType(TestEventMap));
    final point = mapView.surface.markers.single;
    final eventCenter = LatLng(point.latitude, point.longitude);
    final marker = find.byTooltip('Вечер настольных игр');
    final pressFeedback = tester.widget<InkResponse>(
      find.descendant(of: marker, matching: find.byType(InkResponse)),
    );
    expect(pressFeedback.highlightColor, Colors.transparent);
    expect(pressFeedback.splashFactory, NoSplash.splashFactory);
    final peek = find.byType(MapEventPeek);
    final list = find.byKey(const ValueKey('floating-list-surface'));
    final compact = tester.getSize(list).height;
    await tester.tap(find.text('Движи рядом'));
    await tester.pumpAndSettle();
    final expanded = tester.getSize(list).height;
    expect(expanded, greaterThan(compact));
    expect(tester.getCenter(marker).dy, lessThan(tester.getTopLeft(list).dy));

    void expectCamera(LatLng center, double zoom) {
      expect(map.camera.zoom, closeTo(zoom, .001));
      expect(map.camera.center.latitude, closeTo(center.latitude, .000001));
      expect(map.camera.center.longitude, closeTo(center.longitude, .000001));
    }

    Future<TestGesture> holdMarker({double zoom = 16}) async {
      final gesture = await tester.startGesture(tester.getCenter(marker));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 280));
      expect(map.camera.zoom, lessThan(zoom + .1));
      await tester.pumpAndSettle();
      expect(peek, findsOneWidget);
      expectCamera(eventCenter, zoom);
      expect(tester.getSize(list).height, closeTo(compact, .01));
      return gesture;
    }

    final firstHold = await holdMarker();
    expect(options.read(discoveryOptionsProvider).viewport, originalViewport);
    await firstHold.up();
    await tester.pumpAndSettle();
    expect(peek, findsNothing);
    expectCamera(original.center, original.zoom);
    expect(tester.getSize(list).height, closeTo(expanded, .01));

    final draggedHold = await holdMarker();
    await draggedHold.moveBy(const Offset(95, 10));
    await tester.pump(const Duration(milliseconds: 16));
    await draggedHold.moveBy(const Offset(75, 30));
    await draggedHold.up();
    await tester.pumpAndSettle();
    expect(peek, findsNothing);
    expectCamera(original.center, original.zoom);
    expect(options.read(discoveryOptionsProvider).viewport, originalViewport);
    expect(tester.getSize(list).height, closeTo(expanded, .01));

    final gesture = await holdMarker();
    final scaleFinder = find
        .descendant(of: peek, matching: find.byType(AnimatedScale))
        .first;
    await gesture.moveTo(tester.getCenter(scaleFinder));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(scaleFinder).scale, greaterThan(1));
    expectCamera(eventCenter, 16);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Событие'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expectCamera(original.center, original.zoom);
    expect(tester.getSize(list).height, closeTo(expanded, .01));

    await tester.tap(find.text('Движи рядом'));
    await tester.pumpAndSettle();
    map.move(eventCenter, 17);
    await tester.pumpAndSettle();
    final closeHold = await holdMarker(zoom: 17);
    await closeHold.up();
    await tester.pumpAndSettle();
    expectCamera(eventCenter, 17);
  });

  testWidgets('Swiping passive content switches adjacent menu screens', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    final selected = find.byType(AppSegmentedControl<int>);
    int? tab() => tester.widget<AppSegmentedControl<int>>(selected).value;

    final map = find.byType(FlutterMap);
    final controller = tester.widget<FlutterMap>(map).mapController!;
    final center = controller.camera.center;
    await tester.dragFrom(
      tester.getCenter(map) + const Offset(0, -180),
      const Offset(-180, 0),
    );
    await tester.pumpAndSettle();
    expect(tab(), 0);
    expect(
      controller.camera.center.longitude,
      isNot(closeTo(center.longitude, .000001)),
    );

    await _searchMap(tester, 'событие, которого нет');
    await tester.tap(find.text('Движи рядом'));
    await tester.pumpAndSettle();
    await tester.drag(
      find.text('В этой области нет событий'),
      const Offset(-160, 0),
    );
    await tester.pumpAndSettle();
    expect(tab(), 1);
    expect(find.widgetWithText(AppBar, 'Календарь'), findsOneWidget);

    await tester.drag(
      find.byKey(const ValueKey('calendar-pages')),
      const Offset(-160, 0),
    );
    await tester.pumpAndSettle();
    expect(tab(), 1);

    await tester.drag(
      find.widgetWithText(AppBar, 'Календарь'),
      const Offset(-160, 0),
    );
    await tester.pumpAndSettle();
    expect(tab(), 2);

    await tester.drag(
      find.widgetWithText(AppBar, 'Мои события'),
      const Offset(-160, 0),
    );
    await tester.pumpAndSettle();
    expect(tab(), 3);

    await tester.drag(
      find.widgetWithText(AppBar, 'Профиль'),
      const Offset(160, 0),
    );
    await tester.pumpAndSettle();
    expect(tab(), 2);
  });

  testWidgets('Dragging the tab pill slides sideways and preserves the map', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await _pumpApp(tester);
    await tester.pumpAndSettle();
    final map = find.byType(TestEventMap);
    final mapState = tester.state(map);
    final tabs = find.byType(AppSegmentedControl<int>);
    final buttons = find.descendant(of: tabs, matching: find.byType(InkWell));
    final menu = tester.getRect(tabs);
    expect(menu.left, closeTo(12, .01));
    expect(menu.right, closeTo(308, .01));
    expect(tester.getRect(buttons.first).left, closeTo(menu.left + 4, .01));
    expect(tester.getRect(buttons.last).right, closeTo(menu.right - 4, .01));
    final oval = find.descendant(
      of: tabs,
      matching: find.byType(AnimatedPositioned),
    );
    final calendarLabel = find.descendant(
      of: tabs,
      matching: find.byIcon(Icons.calendar_today_outlined),
    );
    final calendarPage = find.widgetWithText(AppBar, 'Календарь');
    final mapTab = find.descendant(
      of: tabs,
      matching: find.byIcon(Icons.explore_outlined),
    );
    expect(
      find.descendant(of: tabs, matching: find.byType(Text)),
      findsNothing,
    );
    final semantics = tester.ensureSemantics();
    try {
      expect(find.bySemanticsLabel('Календарь'), findsOneWidget);
    } finally {
      semantics.dispose();
    }

    final drag = await tester.startGesture(tester.getCenter(oval));
    await drag.moveTo(tester.getCenter(calendarLabel));
    await tester.pump();
    expect(calendarPage, findsNothing);
    await drag.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 45));
    expect(tester.getTopLeft(calendarPage).dx, greaterThan(0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(calendarPage).dx, closeTo(0, .01));
    expect(tester.getRect(tabs).width, closeTo(menu.width, .01));

    await tester.tap(mapTab);
    await tester.pumpAndSettle();
    expect(tester.state(map), same(mapState));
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
