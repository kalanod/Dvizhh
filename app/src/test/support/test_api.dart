import 'package:dio/dio.dart';
import 'package:dvizzh_app/core/config/app_config.dart';
import 'package:dvizzh_app/core/network/api_client.dart';
import 'package:dvizzh_app/core/network/api_providers.dart';
import 'package:dvizzh_app/core/network/mobile_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'memory_refresh_token_store.dart';
import 'mock/mock_api_adapter.dart';

const _testConfig = AppConfig(apiOrigin: 'https://mock.dvizzh.invalid');

ProviderContainer createApiTestContainer({bool clusterEvents = false}) {
  final dio = Dio(BaseOptions(baseUrl: _testConfig.origin.toString()))
    ..httpClientAdapter = MockApiAdapter(clusterEvents: clusterEvents);
  final session = MobileSession(ApiClient(dio), MemoryRefreshTokenStore());
  final container = ProviderContainer(
    overrides: [
      appConfigProvider.overrideWithValue(_testConfig),
      apiClientProvider.overrideWithValue(ApiClient(dio, session)),
      mobileSessionProvider.overrideWithValue(session),
    ],
  );
  addTearDown(() {
    container.dispose();
    session.dispose();
    dio.close(force: true);
  });
  return container;
}
