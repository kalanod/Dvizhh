import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/async_content.dart';
import 'gallery_controller.dart';
import 'gallery_image.dart';
import 'gallery_next.dart';
import 'gallery_preview.dart';
import 'gallery_upload.dart';
import 'photo_viewer.dart';

class GalleryScreen extends ConsumerStatefulWidget {
  const GalleryScreen({super.key, required this.eventId});
  final String eventId;

  @override
  ConsumerState<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends ConsumerState<GalleryScreen> {
  final scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.eventId;
    final provider = galleryProvider(id);
    final state = ref.watch(provider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Галерея'),
        actions: [
          if (state.asData?.value.page.canUpload == true)
            GalleryUpload(
              id,
              onAdded: () {
                if (scroll.hasClients) {
                  scroll.animateTo(
                    0,
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                  );
                }
              },
            ),
          const SizedBox(width: 12),
        ],
      ),
      body: AsyncContent(
        value: state,
        retry: () => ref.invalidate(provider),
        builder: (feed) => RefreshIndicator(
          onRefresh: () async {
            await ref
                .refresh(provider.future)
                .then<void>((_) {}, onError: (Object _) {});
          },
          child: CustomScrollView(
            controller: scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (feed.page.items.isEmpty && !feed.page.hasMore)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: GalleryEmpty()),
                ),
              SliverSafeArea(
                top: false,
                bottom: false,
                minimum: const EdgeInsets.all(6),
                sliver: SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 158,
                    mainAxisSpacing: 4,
                    crossAxisSpacing: 4,
                  ),
                  itemCount:
                      feed.page.items.length + (feed.page.hasMore ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == feed.page.items.length) {
                      return GalleryNext(id, feed, key: ValueKey(feed.offset));
                    }
                    final photo = feed.page.items[index];
                    return Semantics(
                      label: 'Фото ${index + 1}',
                      button: true,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => showPhotoViewer(context, id, index),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: GalleryImage(photo, grid: true),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SliverSafeArea(top: false, sliver: SliverToBoxAdapter()),
            ],
          ),
        ),
      ),
    );
  }
}
