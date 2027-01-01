import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'gallery_controller.dart';

/// Mounted only when the lazy viewport reaches its trailing item.
class GalleryNext extends ConsumerStatefulWidget {
  const GalleryNext(this.id, this.feed, {super.key});
  final String id;
  final GalleryFeed feed;

  @override
  ConsumerState<GalleryNext> createState() => _GalleryNextState();
}

class _GalleryNextState extends ConsumerState<GalleryNext> {
  @override
  void initState() {
    super.initState();
    if (widget.feed.nextError == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
  }

  Future<void> _load() =>
      ref.read(galleryProvider(widget.id).notifier).loadMore();

  @override
  Widget build(BuildContext context) => Center(
    child: widget.feed.nextError == null
        ? const CircularProgressIndicator.adaptive()
        : IconButton.filledTonal(
            tooltip: 'Повторить загрузку',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
  );
}
