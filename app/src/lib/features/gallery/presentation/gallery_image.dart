import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_providers.dart';
import '../domain/gallery_repository.dart';

class GalleryImage extends ConsumerWidget {
  const GalleryImage(
    this.photo, {
    super.key,
    this.grid = false,
    this.original = false,
  });
  final GalleryPhoto photo;
  final bool grid;
  final bool original;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = apiImageProvider(photo.url);
    final image = ref.watch(provider);
    Widget retry() => Center(
      child: IconButton.filledTonal(
        tooltip: 'Загрузить фото ещё раз',
        onPressed: () => ref.invalidate(provider),
        icon: const Icon(Icons.refresh_rounded),
      ),
    );
    final bytes = image.asData?.value;
    if (bytes == null) {
      return image.hasError
          ? retry()
          : const Center(child: CircularProgressIndicator.adaptive());
    }
    return LayoutBuilder(
      builder: (context, box) {
        final pixels = (box.maxWidth * MediaQuery.devicePixelRatioOf(context))
            .ceil();
        final landscape = (photo.width ?? 0) > (photo.height ?? 0);
        final resizeHeight = grid && landscape;
        return Image.memory(
          bytes,
          width: box.maxWidth,
          height: box.maxHeight,
          fit: grid ? BoxFit.cover : BoxFit.contain,
          cacheWidth: !original && !resizeHeight && (photo.width ?? 0) > pixels
              ? pixels
              : null,
          cacheHeight: resizeHeight && (photo.height ?? 0) > pixels
              ? pixels
              : null,
          errorBuilder: (_, _, _) => retry(),
        );
      },
    );
  }
}
