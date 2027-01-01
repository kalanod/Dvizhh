import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/media/media_upload.dart';
import '../../../design_system/action_button.dart';
import 'gallery_controller.dart';

final pickGalleryImageProvider = Provider((ref) => selectImage);

class GalleryUpload extends ConsumerWidget {
  const GalleryUpload(this.eventId, {super.key, this.onAdded});
  final String eventId;
  final VoidCallback? onAdded;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ActionButton.icon(
    label: 'Добавить фото',
    icon: Icons.add_photo_alternate_outlined,
    action: () async {
      final file = await ref.read(pickGalleryImageProvider)();
      if (file == null || !context.mounted) return;
      await ref.read(galleryProvider(eventId).notifier).upload(file.bytes);
      if (context.mounted) onAdded?.call();
    },
  );
}
