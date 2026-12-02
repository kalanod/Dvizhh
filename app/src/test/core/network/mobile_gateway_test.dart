import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dvizzh_app/core/media/media_upload.dart';
import 'package:dvizzh_app/core/network/api_client.dart';
import 'package:dvizzh_app/core/network/mobile_session.dart';
import 'package:dvizzh_app/features/auth/data/api_auth_repository.dart';
import 'package:dvizzh_app/features/events/data/api_event_editor_repository.dart';
import 'package:dvizzh_app/features/events/data/api_event_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/memory_refresh_token_store.dart';

void main() {
  final gateway = Platform.environment['DVIZZH_TEST_GATEWAY'];
  test(
    'Mobile session and protected media through a local Compose gateway',
    () async {
      final uri = Uri.parse(gateway!);
      expect(
        uri.host,
        '127.0.0.1',
        reason: 'Creates test data on an isolated local server.',
      );
      final dio = Dio(BaseOptions(baseUrl: gateway, followRedirects: false));
      addTearDown(() => dio.close(force: true));
      final store = MemoryRefreshTokenStore();
      final anonymous = ApiClient(dio);
      final session = MobileSession(anonymous, store);
      addTearDown(session.dispose);
      final client = ApiClient(dio, session);
      final auth = ApiAuthRepository(client, session);
      final username = 'mobile_qa_${DateTime.now().microsecondsSinceEpoch}';
      final account = await auth.register(
        username: username,
        password: 'Local-gateway-test-1234',
        displayName: 'Mobile QA',
      );
      final oldRefresh = await store.read();
      expect(oldRefresh, isNotNull);

      final restored = MobileSession(anonymous, store);
      addTearDown(restored.dispose);
      final restoredClient = ApiClient(dio, restored);
      final restoredAuth = ApiAuthRepository(restoredClient, restored);
      expect((await restoredAuth.currentAccount())?.id, account.id);
      expect(await store.read(), isNot(oldRefresh));

      final editor = ApiEventEditorRepository(restoredClient);
      final event = await editor.createDraft(account.id, (
        title: 'Mobile gateway test',
        description: '',
        tagIds: const <String>[],
        startsAt: DateTime.now().toUtc().add(const Duration(days: 1)),
        endsAt: null,
        timezone: 'UTC',
        allDay: false,
        format: 'ONLINE',
        place: null,
        onlineUrl: 'https://example.org/mobile-test',
        registrationUrl: null,
        priceMin: null,
        priceMax: null,
        currency: 'RUB',
        capacity: null,
        visibility: 'PUBLIC',
        joinPolicy: 'OPEN',
      ));
      expect(event.status, 'DRAFT');
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAAEUlEQVR4nGP4'
        'z8AARwgWXg4ArpMP8aaUSCMAAAAASUVORK5CYII=',
      );
      final coverId = await MediaUpload(restoredClient)
          .upload(account.id, (name: 'cover.png', bytes: png));
      final covered = await editor.setCover(event.id, account.id, coverId);
      expect(await restoredClient.media(covered.coverUrl!), isNotEmpty);
      await expectLater(
        anonymous.media(covered.coverUrl!),
        throwsA(isA<ApiFailure>()),
      );
      await editor.publish(event.id, account.id);
      final feed = await ApiEventRepository(restoredClient)
          .discover(viewerId: account.id);
      expect(feed.events.any((item) => item.id == event.id), isTrue);

      final access = await restored.access();
      await restoredAuth.logout();
      expect(await store.read(), isNull);
      await expectLater(
        anonymous.request(
          '/auth/me',
          headers: {'Authorization': 'Bearer ${access!.token}'},
        ),
        throwsA(
          isA<ApiFailure>().having((error) => error.status, 'status', 401),
        ),
      );
    },
    skip: gateway == null
        ? 'Set DVIZZH_TEST_GATEWAY to an isolated loopback Compose gateway.'
        : false,
  );
}
