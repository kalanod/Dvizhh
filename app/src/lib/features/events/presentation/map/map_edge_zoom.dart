import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

class MapEdgeZoom extends StatefulWidget {
  const MapEdgeZoom({
    super.key,
    required this.onStart,
    required this.onDelta,
    required this.onEnd,
    required this.onTap,
    this.rightBottomInset = 0,
  });

  final VoidCallback onStart;
  final ValueChanged<double> onDelta;
  final VoidCallback onEnd;
  final VoidCallback onTap;
  final double rightBottomInset;

  @override
  State<MapEdgeZoom> createState() => _MapEdgeZoomState();
}

enum _Edge { left, right }

class _MapEdgeZoomState extends State<MapEdgeZoom>
    with SingleTickerProviderStateMixin {
  late final _curve = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 170),
  );
  final _pointerPosition = <_Edge, Offset>{};
  _Edge? _active;
  _Edge? _side;
  Offset? _point;
  double _startY = 0;

  Offset _local(Offset global) =>
      (context.findRenderObject()! as RenderBox).globalToLocal(global);

  void _start(_Edge side, Offset global) {
    if (_active != null) return;
    final point = _local(global);
    setState(() {
      _active = _side = side;
      _point = point;
      _startY = point.dy;
    });
    _curve.value = 1;
    widget.onStart();
  }

  void _update(_Edge side, Offset global) {
    if (_active != side) return;
    final point = _local(global);
    setState(() => _point = point);
    widget.onDelta(_startY - point.dy);
  }

  void _finish(_Edge side) {
    if (_active != side) return;
    setState(() => _active = null);
    widget.onEnd();
    if (MediaQuery.disableAnimationsOf(context)) {
      _curve.value = 0;
    } else {
      _curve.reverse();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    super.dispose();
  }

  Widget _strip(_Edge side) => Positioned(
    top: 0,
    bottom: side == _Edge.right ? widget.rightBottomInset : 0,
    left: side == _Edge.left ? 0 : null,
    right: side == _Edge.right ? 0 : null,
    width: 40,
    child: Listener(
      onPointerDown: (event) => _pointerPosition[side] = event.position,
      onPointerMove: (event) => _pointerPosition[side] = event.position,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: widget.onTap,
        dragStartBehavior: DragStartBehavior.down,
        onVerticalDragStart: (details) => _start(side, details.globalPosition),
        onVerticalDragUpdate: (details) =>
            _update(side, _pointerPosition[side] ?? details.globalPosition),
        onVerticalDragEnd: (_) => _finish(side),
        onVerticalDragCancel: () => _finish(side),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      IgnorePointer(
        child: AnimatedBuilder(
          animation: _curve,
          builder: (context, _) {
            final point = _point;
            final side = _side;
            if (point == null || side == null || _curve.value == 0) {
              return const SizedBox.shrink();
            }
            return RepaintBoundary(
              child: CustomPaint(
                painter: _EdgeCurvePainter(
                  side,
                  point,
                  Curves.easeOutCubic.transform(_curve.value),
                ),
              ),
            );
          },
        ),
      ),
      Positioned.fill(
        child: IgnorePointer(
          ignoring: _active == null,
          child: const AbsorbPointer(child: SizedBox.expand()),
        ),
      ),
      _strip(_Edge.left),
      _strip(_Edge.right),
    ],
  );
}

class _EdgeCurvePainter extends CustomPainter {
  const _EdgeCurvePainter(this.side, this.point, this.progress);

  final _Edge side;
  final Offset point;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final edge = side == _Edge.right ? size.width : 0.0;
    final y = point.dy.clamp(0.0, size.height);
    final depth = (point.dx.clamp(0.0, size.width) - edge) * progress;
    final tip = edge + depth;
    final path = Path()
      ..moveTo(edge, 0)
      ..cubicTo(edge + depth * .34, y * .30, tip, y * .63, tip, y)
      ..cubicTo(
        tip,
        y + (size.height - y) * .37,
        edge + depth * .34,
        y + (size.height - y) * .70,
        edge,
        size.height,
      )
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF707070).withValues(alpha: .44 * progress),
    );
  }

  @override
  bool shouldRepaint(covariant _EdgeCurvePainter oldDelegate) =>
      oldDelegate.side != side ||
      oldDelegate.point != point ||
      oldDelegate.progress != progress;
}
