import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'map_icon_raster.dart';

const mapUserDotSize = 20.0;

typedef MapUserDotStyle = ({Color fill, Color outline});

MapUserDotStyle mapUserDotStyle(ColorScheme colors) =>
    (fill: const Color(0xFF1674EA), outline: colors.surface);

void _paintDot(Canvas canvas, Size size, MapUserDotStyle style) {
  final center = size.center(Offset.zero);
  canvas.drawCircle(
    center,
    size.shortestSide / 2,
    Paint()..color = style.outline,
  );
  canvas.drawCircle(
    center,
    size.shortestSide / 2 - 3,
    Paint()..color = style.fill,
  );
}

class MapUserDot extends StatelessWidget {
  const MapUserDot({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Вы здесь',
    child: CustomPaint(
      size: const Size.square(mapUserDotSize),
      painter: _UserDotPainter(mapUserDotStyle(Theme.of(context).colorScheme)),
    ),
  );
}

class _UserDotPainter extends CustomPainter {
  const _UserDotPainter(this.style);

  final MapUserDotStyle style;

  @override
  void paint(Canvas canvas, Size size) => _paintDot(canvas, size, style);

  @override
  bool shouldRepaint(_UserDotPainter oldDelegate) => oldDelegate.style != style;
}

Future<ui.Image> drawNativeUserDot(
  MapUserDotStyle style, {
  required double pixelRatio,
}) => rasterizeMapIcon(
  logicalSize: mapUserDotSize,
  pixelRatio: pixelRatio,
  paint: (canvas) =>
      _paintDot(canvas, const Size.square(mapUserDotSize), style),
);
