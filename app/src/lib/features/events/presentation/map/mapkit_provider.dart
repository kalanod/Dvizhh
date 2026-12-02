import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yandex_maps_mapkit_lite/init.dart' as mapkit;

import '../../../../core/config/app_config.dart';

final mapKitAvailableProvider = Provider<bool>((ref) {
  return !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS) &&
      ref.watch(appConfigProvider).mapkitApiKey.trim().isNotEmpty;
});

final mapKitInitializationProvider = FutureProvider<void>((ref) async {
  final key = ref.watch(appConfigProvider).mapkitApiKey.trim();
  await mapkit.initMapkit(apiKey: key, locale: 'ru_RU');
}, retry: (_, _) => null);
