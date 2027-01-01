import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_providers.dart';
import '../../../design_system/tab_swipe.dart';
import '../domain/event.dart';
import 'address_locality.dart';
import 'event_time.dart';

class EventCard extends ConsumerWidget {
  const EventCard({super.key, required this.event});
  final Event event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = displayAddress(ref, event.place);
    return TabSwipeBoundary(
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () =>
              context.pushNamed('event', pathParameters: {'id': event.id}),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (event.coverUrl case final url?)
                EventCover(url: url, height: 140),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      event.title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(eventDateLabel(context, event)),
                    if (place != null && place.isNotEmpty) Text(place),
                    if (event.tags.isNotEmpty)
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final tag in event.tags)
                            Chip(label: Text(tag.label)),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class EventCover extends ConsumerWidget {
  const EventCover({
    super.key,
    required this.url,
    required this.height,
    this.placeholder,
  });

  final Widget? placeholder;
  final String url;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final image = ref.watch(apiImageProvider(url));
    final bytes = image.isLoading ? null : image.asData?.value;
    final placeholder =
        this.placeholder ??
        ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: const Center(child: Icon(Icons.image_outlined)),
        );
    return SizedBox(
      height: height,
      width: double.infinity,
      child: bytes == null
          ? placeholder
          : Image.memory(
              bytes,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => placeholder,
            ),
    );
  }
}
