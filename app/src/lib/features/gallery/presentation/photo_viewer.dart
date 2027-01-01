import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/media/save_photo.dart';
import '../../../core/network/api_providers.dart';
import '../../../design_system/action_button.dart';
import '../../../design_system/app_date.dart';
import '../../../design_system/async_content.dart';
import '../domain/gallery_repository.dart';
import 'gallery_controller.dart';
import 'gallery_image.dart';
import 'gallery_next.dart';

Future<void> showPhotoViewer(BuildContext context, String eventId, int index) =>
    showDialog<void>(
      context: context,
      useSafeArea: false,
      builder: (context) => Dialog.fullscreen(
        child: ScaffoldMessenger(
          child: _PhotoViewer(eventId: eventId, initial: index),
        ),
      ),
    );

class _PhotoViewer extends ConsumerStatefulWidget {
  const _PhotoViewer({required this.eventId, required this.initial});
  final String eventId;
  final int initial;

  @override
  ConsumerState<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends ConsumerState<_PhotoViewer> {
  late final _pages = PageController(initialPage: widget.initial);
  late int _index = widget.initial;
  bool _zoomed = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _save(GalleryPhoto photo) async {
    final save = ref.read(savePhotoProvider);
    final bytes = await ref.read(apiImageProvider(photo.url).future);
    if (!mounted) return;
    await save(bytes, photo.id);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Фото сохранено на устройстве')),
      );
    }
  }

  Future<void> _delete(GalleryPhoto photo) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Удалить фото из галереи?'),
        content: const Text('Фото исчезнет у всех участников события.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    final provider = galleryProvider(widget.eventId);
    await ref.read(provider.notifier).delete(photo);
    if (!mounted) return;
    final remaining = ref.read(provider).asData?.value.page.items.length ?? 0;
    if (remaining == 0) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _zoomed = false;
      _index = _index.clamp(0, remaining - 1);
    });
    if (_pages.hasClients) _pages.jumpToPage(_index);
  }

  @override
  Widget build(BuildContext context) {
    final provider = galleryProvider(widget.eventId);
    final feed = ref.watch(provider);
    final current = feed.asData?.value.page.items.elementAtOrNull(_index);
    return Theme(
      data: ThemeData.dark(),
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          leading: const CloseButton(),
          title: feed.asData == null
              ? null
              : Text('${_index + 1} из ${feed.requireValue.page.total}'),
          centerTitle: true,
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          minimum: const EdgeInsets.all(16),
          child: SizedBox(
            height: 52,
            child: current == null
                ? null
                : Row(
                    children: [
                      Expanded(child: Text(appCompactDate(current.createdAt))),
                      ActionButton.icon(
                        label: 'Сохранить на устройство',
                        icon: Icons.download_rounded,
                        action: () => _save(current),
                      ),
                      if (current.canDelete) ...[
                        const SizedBox(width: 10),
                        ActionButton.icon(
                          label: 'Удалить фото',
                          icon: Icons.delete_outline_rounded,
                          action: () => _delete(current),
                        ),
                      ],
                    ],
                  ),
          ),
        ),
        body: AsyncContent(
          value: feed,
          retry: () => ref.invalidate(provider),
          builder: (data) {
            final photos = data.page.items;
            return PageView.builder(
              controller: _pages,
              physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
              itemCount: photos.length + (data.page.hasMore ? 1 : 0),
              onPageChanged: (index) {
                setState(() {
                  _index = index;
                  _zoomed = false;
                });
                if (index >= photos.length - 3 && data.nextError == null) {
                  ref.read(provider.notifier).loadMore();
                }
              },
              itemBuilder: (_, index) {
                if (index == photos.length) {
                  return GalleryNext(
                    widget.eventId,
                    data,
                    key: ValueKey(data.offset),
                  );
                }
                final photo = photos[index];
                return _ZoomPhoto(photo, (value) {
                  if (_index == index) setState(() => _zoomed = value);
                }, key: ValueKey(photo.id));
              },
            );
          },
        ),
      ),
    );
  }
}

class _ZoomPhoto extends StatefulWidget {
  const _ZoomPhoto(this.photo, this.onZoom, {super.key});
  final GalleryPhoto photo;
  final ValueChanged<bool> onZoom;

  @override
  State<_ZoomPhoto> createState() => _ZoomPhotoState();
}

class _ZoomPhotoState extends State<_ZoomPhoto> {
  final transform = TransformationController();
  bool zoomed = false;

  @override
  void dispose() {
    transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InteractiveViewer(
    transformationController: transform,
    maxScale: 5,
    panEnabled: zoomed,
    onInteractionUpdate: (_) {
      final next = transform.value.getMaxScaleOnAxis() > 1.01;
      if (next != zoomed) {
        setState(() => zoomed = next);
        widget.onZoom(next);
      }
    },
    child: GalleryImage(widget.photo, original: true),
  );
}
