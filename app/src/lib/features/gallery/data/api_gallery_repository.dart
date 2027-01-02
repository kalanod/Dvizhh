import 'dart:typed_data';

import '../../../core/media/media_upload.dart';
import '../../../core/network/api_client.dart';
import '../domain/gallery_repository.dart';

class ApiGalleryRepository implements GalleryRepository {
  const ApiGalleryRepository(this._api, this._upload);
  final ApiClient _api;
  final MediaUpload _upload;

  String _path(String id) => '/events/$id/gallery';

  @override
  Future<GalleryPage> page(
    String eventId, {
    required int offset,
    required int limit,
  }) async {
    final json = await _api.request(
      _path(eventId),
      query: {'offset': offset, 'limit': limit},
    ) as Json;
    return (
      items: decodeList(json['items'], _photo),
      canUpload: json['can_upload'] as bool,
      hasMore: json['has_more'] as bool,
      total: json['total'] as int,
    );
  }

  @override
  Future<GalleryPhoto> upload(String eventId, Uint8List bytes) async =>
      _photo(await _upload.send(_path(eventId), bytes));

  @override
  Future<void> delete(String eventId, String photoId) async {
    await _api.request('${_path(eventId)}/$photoId', method: 'DELETE');
  }

  GalleryPhoto _photo(Json json) => (
    id: json['id'] as String,
    url: json['content_url'] as String,
    canDelete: json['can_delete'] as bool,
    createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
    width: json['width'] as int?,
    height: json['height'] as int?,
  );
}
