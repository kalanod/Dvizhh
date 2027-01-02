import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/async_content.dart';
import 'gallery_controller.dart';
import 'gallery_upload.dart';
import 'photo_viewer.dart';
import 'gallery_image.dart';

class GalleryPreview extends ConsumerWidget {
  const GalleryPreview({super.key, required this.eventId});
  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = galleryProvider(eventId);
    final state = ref.watch(provider);
    final theme = Theme.of(context);
    void open() =>
        context.pushNamed('eventGallery', pathParameters: {'id': eventId});
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: open,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 18, 8, 18),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            'Галерея',
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (state.asData?.value.page.total case final count?
                            when count > 0)
                          Text(
                            '$count',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        const Icon(Icons.chevron_right_rounded, size: 22),
                      ],
                    ),
                  ),
                ),
              ),
              if (state.asData?.value.page.canUpload == true)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: GalleryUpload(eventId),
                ),
            ],
          ),
          AsyncContent(
            value: state,
            retry: () => ref.invalidate(provider),
            builder: (feed) {
              final photos = feed.page.items.take(3).toList();
              final hidden = feed.page.total - photos.length;
              if (photos.isEmpty) return const GalleryEmpty();
              return Column(
                spacing: 4,
                children: [
                  for (final (index, photo) in photos.indexed)
                    AspectRatio(
                      key: ValueKey(photo.id),
                      aspectRatio:
                          (photo.width ?? 0) > 0 && (photo.height ?? 0) > 0
                          ? photo.width! / photo.height!
                          : 4 / 3,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          GestureDetector(
                            onTap: () =>
                                showPhotoViewer(context, eventId, index),
                            child: GalleryImage(photo),
                          ),
                          if (hidden > 0 && index == photos.length - 1)
                            Material(
                              color: const Color(0x99505256),
                              child: InkWell(
                                onTap: open,
                                child: Center(
                                  child: Text(
                                    '+$hidden',
                                    style: theme.textTheme.displayMedium
                                        ?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class GalleryEmpty extends StatelessWidget {
  const GalleryEmpty({super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        Icon(
          Icons.collections_outlined,
          size: 40,
          color: Theme.of(context).colorScheme.primary,
        ),
        const Text('Здесь пока нет фотографий', textAlign: TextAlign.center),
      ],
    ),
  );
}
