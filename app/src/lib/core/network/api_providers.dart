import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import 'api_client.dart';
import 'globalsign_root_r46.dart';
import 'mobile_session.dart';
import 'secure_refresh_token_store.dart';

final _apiTransportProvider = Provider<Dio>((ref) {
  final config = ref.watch(appConfigProvider);
  final origin = config.origin;
  final dio = Dio(
    BaseOptions(
      baseUrl: origin.toString(),
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 20),
      followRedirects: false,
    ),
  );
  // Keep the additional public CA scoped to the production API on Android.
  if (Platform.isAndroid && origin.origin == 'https://dvizzh.space') {
    final context = SecurityContext(withTrustedRoots: true)
      ..setTrustedCertificatesBytes(utf8.encode(globalSignRootR46));
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () => HttpClient(context: context),
    );
  }
  ref.onDispose(() => dio.close(force: true));
  return dio;
});

final mobileSessionProvider = Provider<MobileSession>((ref) {
  final config = ref.watch(appConfigProvider);
  final session = MobileSession(
    ApiClient(ref.watch(_apiTransportProvider)),
    SecureRefreshTokenStore(config.origin),
  );
  ref.onDispose(session.dispose);
  return session;
});

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    ref.watch(_apiTransportProvider),
    ref.watch(mobileSessionProvider),
  );
});

final apiImageProvider = FutureProvider.autoDispose.family((ref, String url) {
  return ref.watch(apiClientProvider).media(url);
});
