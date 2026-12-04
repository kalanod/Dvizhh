import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

class TabSwipeArea extends StatefulWidget {
  const TabSwipeArea({super.key, required this.onStep, required this.child});

  final ValueChanged<int> onStep;
  final Widget child;

  @override
  State<TabSwipeArea> createState() => _TabSwipeAreaState();
}

class _TabSwipeAreaState extends State<TabSwipeArea> {
  double _distance = 0;

  void _finish(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final flung =
        _distance.abs() >= 24 &&
        velocity.abs() >= 500 &&
        velocity.sign == _distance.sign;
    if (_distance.abs() < 64 && !flung) return;

    final forward =
        (_distance < 0) == (Directionality.of(context) == TextDirection.ltr);
    widget.onStep(forward ? 1 : -1);
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.translucent,
    excludeFromSemantics: true,
    gestures: {
      _TabSwipeRecognizer:
          GestureRecognizerFactoryWithHandlers<_TabSwipeRecognizer>(
            () => _TabSwipeRecognizer(debugOwner: this),
            (recognizer) => recognizer
              ..dragStartBehavior = DragStartBehavior.down
              ..onStart = (_) {
                _distance = 0;
              }
              ..onUpdate = (details) {
                _distance += details.primaryDelta ?? 0;
              }
              ..onEnd = _finish,
          ),
    },
    child: widget.child,
  );
}

// Interactive regions keep their own gesture recognizers and hit behavior.
class TabSwipeBoundary extends SingleChildRenderObjectWidget {
  const TabSwipeBoundary({super.key, required Widget super.child});

  @override
  RenderProxyBox createRenderObject(BuildContext context) =>
      _TabSwipeBoundaryBox();
}

class _TabSwipeBoundaryBox extends RenderProxyBox {}

class _TabSwipeRecognizer extends HorizontalDragGestureRecognizer {
  _TabSwipeRecognizer({super.debugOwner});

  @override
  bool isPointerAllowed(PointerEvent event) {
    if (!super.isPointerAllowed(event)) return false;
    final hits = HitTestResult();
    GestureBinding.instance.hitTestInView(hits, event.position, event.viewId);
    return !hits.path.any((entry) => entry.target is _TabSwipeBoundaryBox);
  }
}
