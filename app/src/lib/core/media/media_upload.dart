import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../network/api_client.dart';
import '../network/api_providers.dart';

typedef SelectedImage = ({String name, Uint8List bytes});

Future<SelectedImage?> selectImage() async {
  final file = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    requestFullMetadata: false,
  );
  if (file == null) return null;
  final name = file.name;
  if (!RegExp(r'\.(jpg|jpeg|png|webp)$', caseSensitive: false).hasMatch(name)) {
    throw const FormatException('Подойдут изображения JPEG, PNG и WebP.');
  }
  return (name: name, bytes: await file.readAsBytes());
}

final mediaUploadProvider = Provider<MediaUpload>((ref) {
  return MediaUpload(ref.watch(apiClientProvider));
});

class MediaUpload {
  const MediaUpload(this._api);
  final ApiClient _api;

  Future<String> upload(String ownerId, SelectedImage image) async {
    final result = await send(
      '/media',
      image.bytes,
      query: {'user_id': ownerId, 'filename': image.name},
    );
    return result['id'] as String;
  }

  Future<Json> send(String path, Uint8List bytes, {Json? query}) async {
    final config = await _api.request('/media/config') as Json;
    if (bytes.length > (config['max_bytes'] as int)) {
      throw const FormatException('Изображение превышает допустимый размер.');
    }
    return await _api.request(
      path,
      method: 'POST',
      contentType: 'application/octet-stream',
      query: query,
      body: bytes,
    ) as Json;
  }
}
