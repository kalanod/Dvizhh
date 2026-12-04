import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yandex_maps_mapkit_lite/init.dart' as mapkit;

import '../../../../core/config/app_config.dart';
import '../../../../core/platform/device_location.dart';
import 'event_map_surface.dart';
import 'yandex_event_map.dart';

typedef EventMapRenderer = Widget Function({
  required MapSurfaceState surface,
  required ValueListenable<DeviceCoordinates?> userLocation,
});

final eventMapRendererProvider = FutureProvider<EventMapRenderer>((ref) async {
  if (kIsWeb ||
      (defaultTargetPlatform != TargetPlatform.android &&
          defaultTargetPlatform != TargetPlatform.iOS)) {
    throw const FormatException('Яндекс Карты доступны на Android и iOS.');
  }
  final key = ref.watch(appConfigProvider).mapkitApiKey.trim();
  if (key.isEmpty) {
    throw const FormatException('Для карты требуется ключ Яндекс MapKit.');
  }
  try {
    await mapkit.initMapkit(apiKey: key, locale: 'ru_RU');
  } on Exception {
    throw const FormatException('Не удалось загрузить Яндекс Карты.');
  }
  return YandexEventMap.new;
}, retry: (_, _) => null);
