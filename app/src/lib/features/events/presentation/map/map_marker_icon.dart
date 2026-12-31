import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../domain/event_repository.dart';
import '../event_tag_category_label.dart' show eventCategoryColor;
import 'event_map_surface.dart';
import 'map_icon_raster.dart';

const mapMarkerSize = 52.0;

const _grayscale = ColorFilter.matrix([
  .2126,
  .7152,
  .0722,
  0,
  0,
  .2126,
  .7152,
  .0722,
  0,
  0,
  .2126,
  .7152,
  .0722,
  0,
  0,
  0,
  0,
  0,
  1,
  0,
]);

enum MapMarkerBadgeKind { count, overflow, favorite }

typedef MapMarkerBadge = ({MapMarkerBadgeKind kind, String label});

typedef MapMarkerAppearance = ({
  MapMarkerBadge? badge,
  Color fill,
  Color ink,
  Color border,
  bool selected,
  bool isPast,
});

MapMarkerAppearance markerAppearance(
  ColorScheme scheme,
  EventMarker marker,
  MapMarkerStyle? style, {
  required bool selected,
}) {
  final categoryColor =
      eventCategoryColor(style?.borderColor) ?? scheme.primary;
  // Circle is the first supported shape and the fallback for unknown codes.
  return (
    badge: switch (marker.count) {
      > 99 => (kind: MapMarkerBadgeKind.overflow, label: '99+'),
      >= 2 => (kind: MapMarkerBadgeKind.count, label: marker.count.toString()),
      _ when style?.isFavorite == true => (
        kind: MapMarkerBadgeKind.favorite,
        label: '',
      ),
      _ => null,
    },
    fill: scheme.primary,
    ink: scheme.onPrimary,
    border: categoryColor,
    selected: selected,
    isPast: style?.isPast ?? false,
  );
}

class MapMarkerIcon extends StatelessWidget {
  const MapMarkerIcon({
    super.key,
    required this.appearance,
    required this.bytes,
  });

  final MapMarkerAppearance appearance;
  final Uint8List? bytes;

  @override
  Widget build(BuildContext context) {
    final icon = SizedBox.square(
      dimension: mapMarkerSize,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(painter: _MarkerPainter(appearance, foreground: false)),
          if (bytes case final image?)
            Center(
              child: ClipOval(
                child: Image.memory(
                  image,
                  width: 35,
                  height: 35,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          CustomPaint(painter: _MarkerPainter(appearance, foreground: true)),
        ],
      ),
    );
    return appearance.isPast
        ? ColorFiltered(colorFilter: _grayscale, child: icon)
        : icon;
  }
}

class _MarkerPainter extends CustomPainter {
  const _MarkerPainter(this.appearance, {required this.foreground});

  final MapMarkerAppearance appearance;
  final bool foreground;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    if (foreground) {
      _drawBadge(canvas, center, appearance);
    } else {
      _drawBase(canvas, center, appearance);
    }
  }

  @override
  bool shouldRepaint(covariant _MarkerPainter oldDelegate) =>
      oldDelegate.appearance != appearance;
}

Future<ui.Image> drawNativeMarker(
  MapMarkerAppearance appearance,
  Uint8List? bytes, {
  required double pixelRatio,
}) async {
  const coverSize = 35.0;
  final cover = bytes == null ? null : await _resolveCover(bytes);
  final image = cover?.image;
  try {
    return await rasterizeMapIcon(
      logicalSize: mapMarkerSize,
      pixelRatio: pixelRatio,
      paint: (canvas) {
        const center = Offset(mapMarkerSize / 2, mapMarkerSize / 2);
        if (appearance.isPast) {
          canvas.saveLayer(null, Paint()..colorFilter = _grayscale);
        }
        _drawBase(canvas, center, appearance, placeholder: image == null);
        if (image != null) {
          final imageSize = Size(
            image.width.toDouble(),
            image.height.toDouble(),
          );
          final fit = applyBoxFit(
            BoxFit.cover,
            imageSize,
            const Size.square(coverSize),
          );
          final target = Rect.fromCircle(center: center, radius: coverSize / 2);
          canvas.save();
          canvas.clipPath(Path()..addOval(target));
          canvas.drawImageRect(
            image,
            Alignment.center.inscribe(fit.source, Offset.zero & imageSize),
            target,
            Paint()..filterQuality = FilterQuality.medium,
          );
          canvas.restore();
        }
        _drawBadge(canvas, center, appearance);
        if (appearance.isPast) canvas.restore();
      },
    );
  } finally {
    cover?.dispose();
  }
}

// The list uses Image.memory with these same thumbnail bytes. Resolve the
// same Flutter cache key for every badge, selection and cluster variant.
Future<ImageInfo?> _resolveCover(Uint8List bytes) {
  final stream = MemoryImage(bytes).resolve(ImageConfiguration.empty);
  final result = Completer<ImageInfo?>();
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      stream.removeListener(listener);
      result.complete(info);
    },
    onError: (Object error, StackTrace? stack) {
      stream.removeListener(listener);
      result.complete(null);
    },
  );
  stream.addListener(listener);
  return result.future;
}

void _drawBase(
  Canvas canvas,
  Offset center,
  MapMarkerAppearance appearance, {
  bool placeholder = true,
}) {
  canvas.drawCircle(
    center.translate(0, 2),
    23,
    Paint()..color = const Color(0x33000000),
  );
  canvas.drawCircle(
    center,
    appearance.selected ? 24 : 22,
    Paint()..color = appearance.border,
  );
  canvas.drawCircle(center, 17.5, Paint()..color = appearance.fill);
  if (!placeholder) return;
  final icon = Icons.place_rounded;
  _drawText(
    canvas,
    center,
    String.fromCharCode(icon.codePoint),
    TextStyle(
      color: appearance.ink,
      fontSize: 22,
      fontFamily: icon.fontFamily,
      package: icon.fontPackage,
    ),
  );
}

void _drawBadge(Canvas canvas, Offset center, MapMarkerAppearance appearance) {
  final badge = appearance.badge;
  if (badge == null) return;
  final width = switch (badge.kind) {
    MapMarkerBadgeKind.favorite => 16.0,
    MapMarkerBadgeKind.count => badge.label.length == 1 ? 18.0 : 21.0,
    MapMarkerBadgeKind.overflow => 28.0,
  };
  final bounds = Rect.fromLTWH(
    center.dx + 25 - width,
    center.dy + 9,
    width,
    16,
  );
  final capsule = RRect.fromRectAndRadius(bounds, const Radius.circular(8));
  canvas.drawRRect(capsule.inflate(1), Paint()..color = appearance.border);
  canvas.drawRRect(capsule, Paint()..color = appearance.fill);
  if (badge.kind == MapMarkerBadgeKind.favorite) {
    const icon = Icons.star_rounded;
    _drawText(
      canvas,
      bounds.center,
      String.fromCharCode(icon.codePoint),
      TextStyle(
        color: appearance.ink,
        fontSize: 12,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
      ),
    );
  } else {
    _drawText(
      canvas,
      bounds.center,
      badge.label,
      TextStyle(
        color: appearance.ink,
        fontSize: 10,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

void _drawText(Canvas canvas, Offset center, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(canvas, center - Offset(painter.width / 2, painter.height / 2));
  painter.dispose();
}
