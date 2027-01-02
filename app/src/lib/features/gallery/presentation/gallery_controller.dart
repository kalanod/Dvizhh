import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/media/media_upload.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_providers.dart';
import '../../auth/presentation/session_provider.dart';
import '../data/api_gallery_repository.dart';
import '../domain/gallery_repository.dart';

final galleryRepositoryProvider = Provider<GalleryRepository>((ref) {
  return ApiGalleryRepository(
    ref.watch(apiClientProvider),
    ref.watch(mediaUploadProvider),
  );
});

final galleryProvider = AsyncNotifierProvider.autoDispose
    .family<GalleryController, GalleryFeed, String>(
      GalleryController.new,
      retry: (_, _) => null,
    );

class GalleryFeed {
  const GalleryFeed(this.page, this.offset, {this.nextError});
  final GalleryPage page;
  // Server offset counts rows, including duplicates after a concurrent insert.
  final int offset;
  final Object? nextError;
}

class GalleryController extends AsyncNotifier<GalleryFeed> {
  GalleryController(this.eventId);
  final String eventId;
  static const _limit = 24;
  GalleryFeed? _pending;

  @override
  Future<GalleryFeed> build() async {
    ref.watch(sessionProvider.select((session) => session.value?.id));
    final page = await ref
        .watch(galleryRepositoryProvider)
        .page(eventId, offset: 0, limit: _limit);
    return GalleryFeed(page, page.items.length);
  }

  Future<void> loadMore() async {
    final current = state.asData?.value;
    if (current == null ||
        !current.page.hasMore ||
        identical(_pending, current)) {
      return;
    }
    _pending = current;
    try {
      final next = await ref
          .read(galleryRepositoryProvider)
          .page(eventId, offset: current.offset, limit: _limit);
      if (!ref.mounted || !identical(current, state.asData?.value)) return;
      final seen = current.page.items.map((p) => p.id).toSet();
      state = AsyncData(
        GalleryFeed((
          items: [
            ...current.page.items,
            ...next.items.where((p) => seen.add(p.id)),
          ],
          canUpload: next.canUpload,
          total: next.total,
          hasMore: next.hasMore && next.items.isNotEmpty,
        ), current.offset + next.items.length),
      );
    } catch (error, stack) {
      if (!ref.mounted || !identical(current, state.asData?.value)) return;
      if (!_accessLost(error, stack)) {
        state = AsyncData(
          GalleryFeed(current.page, current.offset, nextError: error),
        );
      }
    } finally {
      if (identical(current, _pending)) _pending = null;
    }
  }

  bool _accessLost(Object error, StackTrace stack) {
    if (error is! ApiFailure || ![401, 403].contains(error.status)) {
      return false;
    }
    state = AsyncError(error, stack);
    return true;
  }

  Future<void> upload(Uint8List bytes) async {
    try {
      final photo = await ref
          .read(galleryRepositoryProvider)
          .upload(eventId, bytes);
      if (!ref.mounted) return;
      final old = state.asData?.value;
      if (old == null) return ref.invalidateSelf();
      if (old.page.items.any((item) => item.id == photo.id)) return;
      _replace(old, [photo, ...old.page.items], 1);
    } catch (error, stack) {
      if (ref.mounted) _accessLost(error, stack);
      rethrow;
    }
  }

  Future<void> delete(GalleryPhoto photo) async {
    try {
      await ref.read(galleryRepositoryProvider).delete(eventId, photo.id);
    } on ApiFailure catch (error, stack) {
      if (ref.mounted) _accessLost(error, stack);
      if (error.status != 404) rethrow;
    }
    if (!ref.mounted) return;
    final old = state.asData?.value;
    if (old == null) return ref.invalidateSelf();
    final items = old.page.items.where((item) => item.id != photo.id).toList();
    if (items.length != old.page.items.length) _replace(old, items, -1);
  }

  void _replace(GalleryFeed old, List<GalleryPhoto> items, int delta) {
    state = AsyncData(
      GalleryFeed((
        items: items,
        total: old.page.total + delta,
        canUpload: old.page.canUpload,
        hasMore: old.page.hasMore,
      ), old.offset + delta),
    );
  }
}
