import 'package:dio/dio.dart';
import 'package:dvizzh_app/core/config/app_config.dart';
import 'package:dvizzh_app/core/network/api_client.dart';
import 'package:dvizzh_app/core/network/api_providers.dart';
import 'package:dvizzh_app/core/network/mobile_session.dart';
import 'package:dvizzh_app/core/platform/device_location.dart';
import 'package:dvizzh_app/features/events/presentation/map/map_user_location.dart';
import 'package:dvizzh_app/features/events/presentation/map/mapkit_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'memory_refresh_token_store.dart';
import 'mock/mock_api_adapter.dart';
import 'test_event_map.dart';

const _testConfig = AppConfig(apiOrigin: 'https://mock.dvizzh.invalid');

ProviderContainer createApiTestContainer({
  bool clusterEvents = false,
  DeviceLocationSource? location,
  Interceptor? interceptor,
  bool useTestMap = true,
  MockApiAdapter? adapter,
  RefreshTokenStore? tokenStore,
}) {
  final dio = Dio(BaseOptions(baseUrl: _testConfig.origin.toString()))
    ..httpClientAdapter =
        adapter ?? MockApiAdapter(clusterEvents: clusterEvents);
  if (interceptor != null) dio.interceptors.add(interceptor);
  final session = MobileSession(
    ApiClient(dio),
    tokenStore ?? MemoryRefreshTokenStore(),
  );
  final container = ProviderContainer(
    overrides: [
      appConfigProvider.overrideWithValue(_testConfig),
      apiClientProvider.overrideWithValue(ApiClient(dio, session)),
      mobileSessionProvider.overrideWithValue(session),
      if (location != null)
        deviceLocationSourceProvider.overrideWithValue(location),
      if (useTestMap)
        eventMapRendererProvider.overrideWith((ref) => TestEventMap.new),
    ],
  );
  addTearDown(() {
    container.dispose();
    session.dispose();
    dio.close(force: true);
  });
  return container;
}
