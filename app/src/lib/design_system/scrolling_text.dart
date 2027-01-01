import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// One line that pans only when clipped. The parent keeps tap and hold gestures.
class ScrollingText extends StatelessWidget {
  const ScrollingText(this.text, {super.key, this.style});
  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    final effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
    final line = Text(
      text,
      style: effectiveStyle,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
    );
    if (MediaQuery.disableAnimationsOf(context)) return line;
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: effectiveStyle),
          textDirection: direction,
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final distance = painter.width - constraints.maxWidth;
        painter.dispose();
        if (distance <= 0) return line;
        return ClipRect(
          child: _Pan(
            key: ValueKey((text, distance)),
            distance: distance,
            child: OverflowBox(
              alignment: AlignmentDirectional.centerStart,
              maxWidth: double.infinity,
              child: line,
            ),
          ),
        );
      },
    );
  }
}

class _Pan extends StatefulWidget {
  const _Pan({super.key, required this.distance, required this.child});
  final double distance;
  final Widget child;

  @override
  State<_Pan> createState() => _PanState();
}

class _PanState extends State<_Pan> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _pause;

  @override
  void initState() {
    super.initState();
    final travel = (widget.distance * 1000 / 36).round().clamp(550, 60000);
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: travel),
    )..addStatusListener(_schedule);
    _schedule(AnimationStatus.dismissed);
  }

  void _schedule(AnimationStatus status) {
    if (status.isAnimating) return;
    _pause = Timer(const Duration(milliseconds: 1100), () {
      if (_controller.isCompleted) {
        _controller.reverse();
      } else {
        _controller.forward();
      }
    });
  }

  @override
  void dispose() {
    _pause?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final delta = Directionality.of(context) == TextDirection.ltr
        ? -widget.distance
        : widget.distance;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (_, child) => Transform.translate(
        offset: Offset(delta * _controller.value, 0),
        child: child,
      ),
    );
  }
}
