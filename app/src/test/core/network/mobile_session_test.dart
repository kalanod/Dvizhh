import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dvizzh_app/core/network/api_client.dart';
import 'package:dvizzh_app/core/network/mobile_session.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/memory_refresh_token_store.dart';
import '../../support/mock/mock_api_adapter.dart';

final _sessionRequired = isA<ApiFailure>().having(
  (error) => error.status,
  'status',
  401,
);

void main() {
  test('Parallel unauthorized requests rotate once and retry once', () async {
    final (adapter, session, store, client) = _fixture();
    await session.login('demo', 'demo12345');
    final firstToken = await store.read();
    adapter.rejectOriginalAccess = true;

    final results = await Future.wait([
      client.request('/auth/me'),
      client.request('/auth/me'),
    ]);

    expect(results.map((result) => (result as Json)['username']), [
      'demo',
      'demo',
    ]);
    expect(adapter.refreshCalls, 1);
    expect(adapter.accountCalls, 4);
    expect(await store.read(), isNot(firstToken));
  });

  test(
    'A temporary refresh failure retains the session, a 401 clears it',
    () async {
      final (adapter, session, store, client) = _fixture();
      await session.login('demo', 'demo12345');
      final token = await store.read();
      adapter.rejectOriginalAccess = true;
      adapter.refreshStatus = 503;

      await expectLater(
        client.request('/auth/me'),
        throwsA(
          isA<ApiFailure>().having((error) => error.status, 'status', 503),
        ),
      );
      expect(await store.read(), token);

      adapter.refreshStatus = 401;
      final revoked = session.revoked.first;
      await expectLater(client.request('/auth/me'), throwsA(_sessionRequired));
      expect(await revoked, session.generation);
      expect(await store.read(), isNull);
    },
  );

  test(
    'Logout keeps the token until the server confirms the request',
    () async {
      final (adapter, session, store, client) = _fixture();
      await session.login('demo', 'demo12345');
      final token = await store.read();
      adapter.rejectLogout = true;
      await expectLater(session.logout(), throwsA(isA<ApiFailure>()));
      expect(await store.read(), token);
      expect((await client.request('/auth/me') as Json)['username'], 'demo');

      adapter.rejectLogout = false;
      await session.logout();
      expect(await store.read(), isNull);
      await expectLater(client.request('/auth/me'), throwsA(_sessionRequired));
    },
  );
}

(_Adapter, MobileSession, RefreshTokenStore, ApiClient) _fixture() {
  final adapter = _Adapter();
  final dio = Dio(BaseOptions(baseUrl: 'https://mock.dvizzh.invalid'))
    ..httpClientAdapter = adapter;
  final store = MemoryRefreshTokenStore();
  final session = MobileSession(ApiClient(dio), store);
  addTearDown(() => dio.close(force: true));
  addTearDown(session.dispose);
  return (adapter, session, store, ApiClient(dio, session));
}

class _Adapter implements HttpClientAdapter {
  final _mock = MockApiAdapter();
  final _parallel = Completer<void>();
  int refreshCalls = 0;
  int accountCalls = 0;
  int? refreshStatus;
  bool rejectOriginalAccess = false;
  bool rejectLogout = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    switch (options.uri.path) {
      case '/api/auth/me':
        accountCalls++;
        if (accountCalls == 2) _parallel.complete();
        if (rejectOriginalAccess &&
            options.headers['authorization'] == 'Bearer mock-access-1') {
          return _error(401);
        }
      case '/api/auth/mobile/refresh':
        refreshCalls++;
        if (refreshStatus case final status?) return _error(status);
        await _parallel.future;
      case '/api/auth/mobile/logout' when rejectLogout:
        return _error(503);
    }
    return _mock.fetch(options, requestStream, cancelFuture);
  }

  ResponseBody _error(int status) => ResponseBody.fromBytes(
    utf8.encode('{"detail":"Requested test failure"}'),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) => _mock.close(force: force);
}
