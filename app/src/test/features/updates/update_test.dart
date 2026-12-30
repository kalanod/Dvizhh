import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dvizzh_app/core/config/installed_build.dart';
import 'package:dvizzh_app/core/network/api_providers.dart';
import 'package:dvizzh_app/features/updates/data/skipped_build_store.dart';
import 'package:dvizzh_app/features/updates/data/update_repository.dart';
import 'package:dvizzh_app/features/updates/presentation/update_controller.dart';
import 'package:dvizzh_app/features/updates/presentation/update_gate.dart';
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const installed = InstalledBuild(
  version: '1.2.3',
  build: 42,
  channel: 'beta',
  updateDirectory: 'test',
);
final manifest = {
  'platform': 'android',
  'channel': 'beta',
  'latest_build': 48,
  'minimum_build': 42,
  'version': '2.0.0',
  'download_url': '/updates/android/48.apk',
  'sha256': 'a' * 64,
  'size_bytes': 3,
  'release_notes': ['Улучшена карта'],
};

class _Server implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  int status = 200;
  Object? payload = manifest;
  List<int> bytes = [1, 2, 3];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (options.path.endsWith('.apk')) {
      return ResponseBody.fromBytes(bytes, status);
    }
    return ResponseBody.fromString(
      status == 204 ? '' : jsonEncode(payload),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

ProviderContainer _container(
  _Server server, [
  InstalledBuild? build = installed,
]) {
  final container = ProviderContainer(
    overrides: [installedBuildProvider.overrideWithValue(build)],
  );
  container.read(apiTransportProvider).httpClientAdapter = server;
  addTearDown(container.dispose);
  return container;
}

class _UnavailableStore implements SkippedBuildStore {
  @override
  Future<int?> read() async => throw const FileSystemException();
  @override
  Future<void> write(int build) async => throw const FileSystemException();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  final store = SkippedBuildStore(
    Uri.parse('https://dvizzh.space'),
    installed.channel,
  );

  testWidgets('Startup tolerates an older or unavailable Android host', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(InstalledBuild.bridge, (call) async {
      throw MissingPluginException();
    });
    expect(await InstalledBuild.load(), isNull);
    var called = false;
    messenger.setMockMethodCallHandler(InstalledBuild.bridge, (call) async {
      called = true;
      throw PlatformException(code: 'unavailable');
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(InstalledBuild.bridge, null),
    );
    expect(await InstalledBuild.load(), isNull);
    expect(called, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  test('Rejects an inconsistent or untrusted manifest', () {
    for (final change in [
      {'download_url': 'https://example.com/updates/android/48.apk'},
      {'download_url': '/updates/android/47.apk'},
      {'sha256': 'bad'},
      {'minimum_build': 49},
      {'channel': 'googlePlay'},
      {'size_bytes': 512 * 1024 * 1024 + 1},
    ]) {
      expect(
        () => decodeRelease({...manifest, ...change}),
        throwsFormatException,
      );
    }
  });

  test(
    'Store builds send version headers without a direct upgrade flow',
    () async {
      final server = _Server();
      final container = _container(
        server,
        const InstalledBuild(
          version: '2.0.0',
          build: 48,
          channel: 'googlePlay',
        ),
      );
      expect(container.read(updateControllerProvider), isNull);
      await container.read(apiTransportProvider).get<dynamic>('/api/test');
      final headers = server.requests.single.headers;
      expect(headers['X-Dvizh-Build'], '48');
      expect(headers['X-Dvizh-Channel'], 'googlePlay');
    },
  );

  test('API rejection is distinct from an ordinary conflict', () async {
    final server = _Server()
      ..status = 409
      ..payload = {'code': 'CONFLICT'};
    final container = _container(server);
    final dio = container.read(apiTransportProvider);
    await expectLater(
      dio.get<dynamic>('/api/test'),
      throwsA(isA<DioException>()),
    );
    expect(container.read(buildRejectedProvider), isFalse);
    server.payload = {'code': 'APP_UPDATE_REQUIRED'};
    await expectLater(
      dio.get<dynamic>('/api/test'),
      throwsA(isA<DioException>()),
    );
    expect(container.read(buildRejectedProvider), isTrue);
  });

  test('An incomplete download never replaces the ready file', () async {
    final directory = await Directory.systemTemp.createTemp(
      'dvizh-update-test',
    );
    addTearDown(() => directory.delete(recursive: true));
    final server = _Server();
    final container = _container(server);
    final repository = DirectUpdateRepository(
      container.read(apiTransportProvider),
      directory.path,
    );
    addTearDown(repository.dispose);
    final update = (await repository.check())!;
    final progress = <double>[];
    await repository.download(update, progress.add);
    expect(progress.last, 1);
    final target = File('${directory.path}/update.apk');
    expect(await target.readAsBytes(), [1, 2, 3]);
    for (final invalid in [
      [9, 9],
      [9, 9, 9, 9],
    ]) {
      server.bytes = invalid;
      await expectLater(
        repository.download(update, progress.add),
        throwsFormatException,
      );
      expect(await target.readAsBytes(), [1, 2, 3]);
      expect(await File('${target.path}.part').exists(), isFalse);
    }
    for (final request in server.requests) {
      expect(request.followRedirects, isFalse);
      expect(request.headers.containsKey('Authorization'), isFalse);
      expect(request.headers['X-Dvizh-Channel'], 'beta');
    }
  });

  test(
    'A retry after allowing unknown apps reuses the downloaded file',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'dvizh-update-test',
      );
      addTearDown(() => directory.delete(recursive: true));
      final server = _Server();
      final repository = DirectUpdateRepository(
        _container(server).read(apiTransportProvider),
        directory.path,
      );
      addTearDown(repository.dispose);
      final controller = UpdateController(installed, repository, store);
      addTearDown(controller.dispose);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var calls = 0;
      messenger.setMockMethodCallHandler(InstalledBuild.bridge, (call) async {
        expect(call.method, 'install');
        expect(call.arguments, {'build': 48, 'size': 3, 'sha256': 'a' * 64});
        return calls++ == 0 ? 'permission' : 'started';
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(InstalledBuild.bridge, null),
      );
      await controller.check();
      await Future.wait([controller.install(), controller.install()]);
      expect(controller.stage, UpdateStage.permission);
      await controller.install();
      expect(controller.stage, UpdateStage.started);
      expect(calls, 2);
      expect(server.requests, hasLength(2));
    },
  );

  test(
    'Skipped releases survive restart unless mandatory or superseded',
    () async {
      final server = _Server();
      final repository = DirectUpdateRepository(
        _container(server).read(apiTransportProvider),
        'test',
      );
      addTearDown(repository.dispose);
      Future<UpdateController> launch([SkippedBuildStore? preference]) async {
        final controller = UpdateController(
          installed,
          repository,
          preference ?? store,
        );
        addTearDown(controller.dispose);
        await controller.check();
        return controller;
      }

      (await launch()).dismiss();
      final again = await launch();
      expect(again.visible, isTrue);
      await again.skip();
      expect((await launch()).visible, isFalse);
      server.payload = {...manifest, 'minimum_build': 43};
      final mandatory = await launch();
      expect(mandatory.visible, isTrue);
      await mandatory.skip();
      expect(mandatory.visible, isTrue);
      server.payload = {
        ...manifest,
        'latest_build': 49,
        'download_url': '/updates/android/49.apk',
      };
      expect((await launch()).visible, isTrue);

      final unavailable = await launch(_UnavailableStore());
      expect(unavailable.visible, isTrue);
      await unavailable.skip();
      expect(unavailable.visible, isFalse);
    },
  );

  testWidgets(
    'Optional updates can be dismissed. API rejection locks the app.',
    (tester) async {
      final server = _Server();
      final container = _container(server);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            builder: (context, child) => UpdateGate(child: child!),
            home: const Scaffold(body: Text('События')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Улучшена карта'), findsOneWidget);
      expect(find.text('Пропустить версию'), findsOneWidget);
      await tester.tap(find.text('Позже'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Улучшена карта'), findsNothing);
      server.status = 503;
      container.read(buildRejectedProvider.notifier).reject();
      await tester.pumpAndSettle();
      expect(find.text('Обновите Движж'), findsOneWidget);
      expect(find.text('Позже'), findsNothing);
      expect(find.text('Пропустить версию'), findsNothing);
      server.status = 200;
      server.payload = {
        ...manifest,
        'latest_build': 49,
        'minimum_build': 49,
        'version': '2.1.0',
        'download_url': '/updates/android/49.apk',
      };
      await tester.tap(find.text('Повторить'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2.1.0'), findsOneWidget);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.text('Обновите Движж'), findsOneWidget);
    },
  );

  test(
    'Offline, absent and current releases do not block until rejection',
    () async {
      final server = _Server()..status = 503;
      final repository = DirectUpdateRepository(
        _container(server).read(apiTransportProvider),
        'test',
      );
      addTearDown(repository.dispose);
      final controller = UpdateController(installed, repository, store);
      addTearDown(controller.dispose);
      await controller.check();
      expect(controller.visible, isFalse);
      server.status = 204;
      await controller.check();
      expect(controller.visible, isFalse);
      server.status = 200;
      server.payload = {
        ...manifest,
        'latest_build': 42,
        'download_url': '/updates/android/42.apk',
      };
      await controller.check();
      expect(controller.visible, isFalse);
      server.payload = {...manifest, 'minimum_build': 43};
      await controller.check();
      controller.dismiss();
      expect(controller.visible, isTrue);
      expect(controller.mandatory, isTrue);
      server.status = 503;
      await controller.check();
      expect(controller.mandatory, isTrue);
    },
  );
}
