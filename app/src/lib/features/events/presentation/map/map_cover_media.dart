import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_providers.dart';
import '../../../auth/presentation/session_provider.dart';

final _mapCoverMediaCacheProvider = Provider<_MapCoverMediaCache>((ref) {
  ref.watch(sessionProvider.select((session) => session.value?.id));
  return _MapCoverMediaCache(ref.watch(apiClientProvider));
});

final mapCoverMediaProvider = FutureProvider.autoDispose
    .family<Uint8List?, String>(
      (ref, url) => ref.watch(_mapCoverMediaCacheProvider).load(url),
    );

class _MapCoverMediaCache {
  _MapCoverMediaCache(this._api);

  static const _budget = 8 * 1024 * 1024;
  final ApiClient _api;
  final _bytes = <String, Uint8List>{};
  var _used = 0;

  Future<Uint8List?> load(String url) async {
    final cached = _bytes.remove(url);
    if (cached != null) {
      _bytes[url] = cached;
      return cached;
    }
    try {
      final source = await _api.media(url);
      if (source.lengthInBytes > _budget) return null;
      final image = await _thumbnail(source);
      if (image == null) return null;
      final previous = _bytes.remove(url);
      _used += image.lengthInBytes - (previous?.lengthInBytes ?? 0);
      _bytes[url] = image;
      while (_used > _budget || _bytes.length > 96) {
        _used -= _bytes.remove(_bytes.keys.first)!.lengthInBytes;
      }
      return image;
    } catch (_) {
      return null;
    }
  }
}

Future<Uint8List?> _thumbnail(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      if (width <= 96 && height <= 96) return const ui.TargetImageSize();
      return width >= height
          ? const ui.TargetImageSize(width: 96)
          : const ui.TargetImageSize(height: 96);
    },
  );
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final thumbnail = await image.toByteData(format: ui.ImageByteFormat.png);
      return thumbnail?.buffer.asUint8List(
        thumbnail.offsetInBytes,
        thumbnail.lengthInBytes,
      );
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}
