import 'dart:typed_data';

typedef GalleryPhoto = ({
  String id,
  String url,
  bool canDelete,
  DateTime createdAt,
  int? width,
  int? height,
});

typedef GalleryPage = ({
  List<GalleryPhoto> items,
  bool canUpload,
  bool hasMore,
  int total,
});

abstract interface class GalleryRepository {
  Future<GalleryPage> page(
    String eventId, {
    required int offset,
    required int limit,
  });
  Future<GalleryPhoto> upload(String eventId, Uint8List bytes);
  Future<void> delete(String eventId, String photoId);
}
