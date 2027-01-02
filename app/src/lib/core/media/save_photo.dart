import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';

final savePhotoProvider = Provider<Future<void> Function(Uint8List, String)>(
  (ref) => savePhoto,
);

Future<void> savePhoto(Uint8List bytes, String id) async {
  final name = 'dvizzh-$id';
  try {
    if (!await Gal.requestPermission()) {
      throw const FormatException(_permissionMessage);
    }
    try {
      await Gal.putImageBytes(bytes, name: name);
    } on GalException catch (error) {
      // Preserve the original unless PhotoKit rejects the WebP resource.
      if (!Platform.isIOS ||
          error.type != GalExceptionType.notSupportedFormat) {
        rethrow;
      }
      await Gal.putImageBytes(await _toPng(bytes), name: name);
    }
  } on GalException catch (error) {
    throw FormatException(switch (error.type) {
      GalExceptionType.permissionDenied => _permissionMessage,
      GalExceptionType.notEnoughSpace => 'На устройстве недостаточно места.',
      GalExceptionType.notSupportedFormat =>
        'Устройство не поддерживает формат фото.',
      GalExceptionType.unexpected => _saveError,
    });
  } on FormatException {
    rethrow;
  } on Exception {
    throw const FormatException(_saveError);
  }
}

const _permissionMessage =
    'Разрешите сохранение фото в настройках приложения на устройстве.';
const _saveError = 'Не удалось сохранить фото. Попробуйте ещё раз.';

Future<Uint8List> _toPng(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final frame = await codec.getNextFrame();
    try {
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw const FormatException(_saveError);
      return Uint8List.sublistView(data);
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}
