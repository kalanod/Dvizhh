import 'package:flutter/widgets.dart';

class TabBranchTransition extends StatefulWidget {
  const TabBranchTransition({
    super.key,
    required this.index,
    required this.branches,
  });

  final int index;
  final List<Widget> branches;

  @override
  State<TabBranchTransition> createState() => _TabBranchTransitionState();
}

class _TabBranchTransitionState extends State<TabBranchTransition>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    value: 1,
  );
  Map<int, Tween<double>> _slides = const {};

  double get _progress => Curves.easeInOutCubic.transform(_animation.value);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && _slides.isNotEmpty) {
      _animation.stop();
      _slides = const {};
    }
  }

  @override
  void didUpdateWidget(covariant TabBranchTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _animation.stop();
      _slides = const {};
      return;
    }

    final direction = widget.index > oldWidget.index ? 1.0 : -1.0;
    final offsets = <int, double>{
      oldWidget.index: 0,
      if (_animation.isAnimating)
        for (final entry in _slides.entries)
          entry.key: entry.value.transform(_progress),
    };
    _slides = {
      for (final entry in offsets.entries)
        if (entry.key != widget.index && entry.value.abs() < 1)
          entry.key: Tween(begin: entry.value, end: -direction),
      widget.index: Tween(begin: offsets[widget.index] ?? direction, end: 0),
    };
    _animation.forward(from: 0);
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context) == TextDirection.ltr
        ? 1.0
        : -1.0;
    final selected = widget.index;
    final indices = [
      for (var index = 0; index < widget.branches.length; index++)
        if (index != selected) index,
      selected,
    ];

    return AnimatedBuilder(
      animation: _animation,
      builder: (context, _) => ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            for (final index in indices) _branch(index, selected, direction),
          ],
        ),
      ),
    );
  }

  Widget _branch(int index, int selected, double direction) {
    final active = selected == index;
    final slide = _animation.isAnimating ? _slides[index] : null;
    final visible = active || slide != null;
    return Offstage(
      key: ValueKey(index),
      offstage: !visible,
      child: TickerMode(
        enabled: visible,
        child: ExcludeFocus(
          excluding: !active,
          child: ExcludeSemantics(
            excluding: !active,
            child: IgnorePointer(
              ignoring: !active,
              child: FractionalTranslation(
                translation: Offset(
                  (slide?.transform(_progress) ?? 0) * direction,
                  0,
                ),
                child: widget.branches[index],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
