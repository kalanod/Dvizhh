import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../design_system/scrolling_text.dart';
import '../domain/event.dart';
import 'address_locality.dart';
import 'discovery_options.dart';

Uri externalPlaceUri(EventPlace place, TargetPlatform platform) {
  final lat = place.latitude;
  final lon = place.longitude;
  final coords = lat == null || lon == null ? null : '$lat,$lon';
  final label = place.label;
  if (platform == TargetPlatform.iOS) {
    return Uri.https('maps.apple.com', '/', {
      'll': ?coords,
      'q': label.isEmpty ? coords! : label,
    });
  }
  final target = coords == null
      ? label
      : label.isEmpty
      ? coords
      : '$coords($label)';
  return Uri.parse('geo:${coords ?? "0,0"}?q=${Uri.encodeComponent(target)}');
}

class EventPlaceActions extends ConsumerWidget {
  const EventPlaceActions({super.key, required this.event});
  final Event event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = event.place;
    if (place == null) return const SizedBox.shrink();
    final latitude = place.latitude;
    final longitude = place.longitude;
    final label = place.label;
    final located = latitude != null && longitude != null;
    if (!located && label.isEmpty) return const SizedBox.shrink();
    final display = displayAddress(ref, place)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    void message(String text) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
          );
      }
    }

    void showOnMap() {
      if (!located) {
        message(
          'Для этого адреса нет координат. Откройте его во внешних картах.',
        );
        return;
      }
      ref
          .read(discoveryOptionsProvider.notifier)
          .focus(
            MapFocus((
              occurrenceId: event.occurrenceId,
              latitude: latitude,
              longitude: longitude,
            ), event.title),
          );
      context.go('/');
    }

    Future<void> copy() async {
      try {
        await Clipboard.setData(
          ClipboardData(text: label.isEmpty ? '$latitude, $longitude' : label),
        );
        message(label.isEmpty ? 'Координаты скопированы' : 'Адрес скопирован');
      } on PlatformException {
        message('Не удалось скопировать адрес');
      }
    }

    Future<void> openMaps() async {
      try {
        if (await launchUrl(
          externalPlaceUri(place, defaultTargetPlatform),
          mode: LaunchMode.externalApplication,
        )) {
          return;
        }
      } on PlatformException {
        // No application is registered for the map intent.
      }
      message('Не удалось открыть приложение карт');
    }

    const height = 48.0;
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Expanded(
            child: Material(
              color: colors.surfaceContainer,
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const ValueKey('event-place'),
                onTap: showOnMap,
                onLongPress: copy,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    spacing: 8,
                    children: [
                      Icon(
                        Icons.place_outlined,
                        size: 20,
                        color: colors.primary,
                      ),
                      Expanded(
                        child: ScrollingText(
                          display.isEmpty ? 'Показать на карте' : display,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton.filledTonal(
            tooltip: 'Открыть в картах',
            style: IconButton.styleFrom(
              fixedSize: const Size.square(height),
              shape: const CircleBorder(),
            ),
            onPressed: openMaps,
            icon: const Icon(Icons.route_outlined),
          ),
        ],
      ),
    );
  }
}
