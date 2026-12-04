import 'package:flutter/widgets.dart';

import '../discovery_options.dart';
import 'event_map_surface.dart';

class MapCreationPin extends StatelessWidget {
  const MapCreationPin({
    super.key,
    required this.point,
    required this.cameraFrames,
    required this.project,
  });

  final GeoPoint point;
  final Listenable cameraFrames;
  final MapOffsetFromCenter project;

  static const _size = Size(28, 36);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => ListenableBuilder(
      listenable: cameraFrames,
      builder: (context, child) {
        final offset = project(point);
        if (offset == null) return const SizedBox.expand();
        final tip = constraints.biggest.center(Offset.zero) + offset;
        return Stack(
          children: [
            Positioned(
              left: tip.dx - _size.width / 2,
              top: tip.dy - _size.height,
              child: child!,
            ),
          ],
        );
      },
      child: const CustomPaint(
        key: ValueKey('map-creation-pin'),
        size: _size,
        painter: _PinPainter(),
      ),
    ),
  );
}

class _PinPainter extends CustomPainter {
  const _PinPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    final path = Path()
      ..moveTo(x, size.height)
      ..cubicTo(11, 30, 1, 21, 1, 14)
      ..cubicTo(1, 6, 6, 1, x, 1)
      ..cubicTo(22, 1, 27, 6, 27, 14)
      ..cubicTo(27, 21, 17, 30, x, size.height)
      ..close();
    canvas.drawShadow(path, const Color(0x66000000), 3, false);
    canvas.drawPath(path, Paint()..color = const Color(0xFFD52F39));
    canvas.drawCircle(
      Offset(x, 14),
      5,
      Paint()..color = const Color(0xFFFFFFFF),
    );
  }

  @override
  bool shouldRepaint(covariant _PinPainter oldDelegate) => false;
}
