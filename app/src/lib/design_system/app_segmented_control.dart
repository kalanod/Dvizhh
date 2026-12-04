import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

class AppSegmentedControl<T extends Object> extends StatefulWidget {
  const AppSegmentedControl({
    super.key,
    this.label,
    required this.options,
    this.icons = const {},
    this.scrollable = false,
    this.scrollPadding = EdgeInsets.zero,
    this.trackBorderRadius,
    required this.value,
    this.position,
    this.onLongPress,
    required this.onChanged,
  }) : assert(options.length >= 2);

  final String? label;
  final Map<T, String> options;
  final Map<T, Widget> icons;
  final bool scrollable;
  final EdgeInsetsGeometry scrollPadding;
  final BorderRadiusGeometry? trackBorderRadius;
  final T? value;

  /// Fractional index in the insertion order of [options] while paging.
  final double? position;
  final void Function(T value, BuildContext anchor)? onLongPress;
  final ValueChanged<T>? onChanged;

  @override
  State<AppSegmentedControl<T>> createState() => _AppSegmentedControlState<T>();
}

class _AppSegmentedControlState<T extends Object>
    extends State<AppSegmentedControl<T>> {
  final _trackKey = GlobalKey();
  final _indicatorKey = GlobalKey();
  final _selectedSegmentKey = GlobalKey();
  late Map<T, double> _naturalWidths;
  static const _horizontalPadding = 12.0;
  double? _dragStart;
  double? _dragAnchor;
  double? _dragCenter;
  bool _wasPaging = false;

  @override
  void initState() {
    super.initState();
    _centerSelection();
  }

  void _centerSelection({bool followIndicator = false}) {
    if (!widget.scrollable) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final key = followIndicator ? _indicatorKey : _selectedSegmentKey;
      final target = key.currentContext;
      if (!mounted || target == null || !widget.scrollable) return;
      final duration =
          followIndicator || MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 240);
      final page = widget.position;
      final options = widget.options.keys;
      final atStart = page == null ? widget.value == options.first : page <= 0;
      final atEnd = page == null
          ? widget.value == options.last
          : page >= options.length - 1;
      if (_dragCenter == null && (atStart || atEnd)) {
        // Reveal the outer padding as well as the edge tab.
        final scroll = Scrollable.of(target, axis: Axis.horizontal).position;
        final edge = atStart ? scroll.minScrollExtent : scroll.maxScrollExtent;
        if (edge != scroll.pixels) {
          if (duration == Duration.zero) {
            scroll.jumpTo(edge);
          } else {
            scroll.animateTo(
              edge,
              duration: duration,
              curve: Curves.easeOutCubic,
            );
          }
        }
        return;
      }
      Scrollable.ensureVisible(
        target,
        alignment: .5,
        duration: duration,
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _measureOptions();
  }

  @override
  void didUpdateWidget(covariant AppSegmentedControl<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _wasPaging = oldWidget.position != null;
    final selectionChanged = widget.value != oldWidget.value;
    if (widget.position != oldWidget.position ||
        (selectionChanged && widget.position != null)) {
      _centerSelection(followIndicator: true);
    } else if (selectionChanged) {
      _centerSelection();
    }
    if (!mapEquals(oldWidget.options, widget.options) ||
        !setEquals(oldWidget.icons.keys.toSet(), widget.icons.keys.toSet())) {
      _measureOptions();
      _resetDrag();
    } else if (widget.onChanged == null || widget.value != oldWidget.value) {
      _resetDrag();
    }
  }

  void _measureOptions() {
    final textTheme = Theme.of(context).textTheme;
    final style = textTheme.labelLarge;
    final direction = Directionality.of(context);
    _naturalWidths = {
      for (final option in widget.options.entries)
        option.key: widget.icons.containsKey(option.key)
            ? 56.0
            : math.max(
                44.0,
                _measureLabel(context, option.value, style, direction) +
                    2 * _horizontalPadding,
              ),
    };
  }

  void _resetDrag() {
    _dragStart = null;
    _dragAnchor = null;
    _dragCenter = null;
  }

  void _endDrag([T? choice]) {
    setState(_resetDrag);
    if (choice != null && choice != widget.value) {
      widget.onChanged?.call(choice);
    } else {
      _centerSelection();
    }
  }

  double _indicatorCenter(double fallback) {
    final indicator = _indicatorKey.currentContext?.findRenderObject();
    final track = _trackKey.currentContext?.findRenderObject();
    if (indicator is! RenderBox ||
        track is! RenderBox ||
        !indicator.hasSize ||
        !track.hasSize) {
      return fallback;
    }
    return track
        .globalToLocal(
          indicator.localToGlobal(indicator.size.center(Offset.zero)),
        )
        .dx;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final enabled = widget.onChanged != null;
    final direction = Directionality.of(context);
    final logical = widget.options.keys;
    final values =
        (direction == TextDirection.rtl ? logical.toList().reversed : logical)
            .toList(growable: false);
    final selectedValue = widget.value;
    final selected = selectedValue == null ? -1 : values.indexOf(selectedValue);
    assert(selectedValue == null || selected >= 0);
    final textStyle = theme.textTheme.labelLarge;
    final radius = BorderRadius.circular(999);
    const trackPadding = 4.0;

    final naturalWidths = [for (final value in values) _naturalWidths[value]!];
    final idealWidth = naturalWidths.fold(0.0, (total, width) => total + width);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.label case final label?)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 8, bottom: 6),
            child: Text(label, style: theme.textTheme.labelLarge),
          ),
        LayoutBuilder(
          builder: (context, constraints) {
            final availableWidth = constraints.maxWidth - 2 * trackPadding;
            final width = widget.scrollable || !constraints.hasBoundedWidth
                ? idealWidth
                : availableWidth;
            if (width <= 0) return const SizedBox.shrink();
            final minimum = math.min(44.0, width / values.length);
            final minimumTotal = minimum * values.length;
            final extraPerSegment =
                math.max(0.0, width - idealWidth) / values.length;
            final factor = width >= idealWidth
                ? 1.0
                : (width - minimumTotal) / (idealWidth - minimumTotal);
            final spans = <_SegmentSpan>[];
            var left = 0.0;
            for (final natural in naturalWidths) {
              final itemWidth =
                  minimum + (natural - minimum) * factor + extraPerSegment;
              spans.add((left: left, width: itemWidth));
              left += itemWidth;
            }
            final chosen = selected < 0 ? null : spans[selected];
            final logicalPosition = widget.position?.clamp(
              0.0,
              (spans.length - 1).toDouble(),
            );
            final position = logicalPosition == null
                ? null
                : direction == TextDirection.rtl
                ? spans.length - 1 - logicalPosition
                : logicalPosition;
            final center =
                _dragCenter ??
                (position == null ? null : _centerAtPosition(spans, position));
            final indicator = center == null ? chosen : _spanAt(spans, center);
            final highlighted = _dragCenter != null
                ? _indexAt(spans, _dragCenter!)
                : position?.round() ?? selected;

            Widget dragRegion(
              Widget child,
              _SegmentSpan chosen,
            ) => GestureDetector(
              excludeFromSemantics: true,
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onHorizontalDragStart: enabled
                  ? (details) {
                      final renderedCenter = _indicatorCenter(_center(chosen));
                      setState(() {
                        _wasPaging = false;
                        _dragStart = details.globalPosition.dx;
                        _dragCenter = _dragAnchor = renderedCenter;
                      });
                    }
                  : null,
              onHorizontalDragUpdate: enabled
                  ? (details) {
                      if (_dragStart case final start?) {
                        setState(() {
                          _dragCenter =
                              (_dragAnchor! + details.globalPosition.dx - start)
                                  .clamp(
                                    _center(spans.first),
                                    _center(spans.last),
                                  );
                        });
                        _centerSelection(followIndicator: true);
                      }
                    }
                  : null,
              onHorizontalDragEnd: enabled
                  ? (_) => _endDrag(
                      values[_indexAt(spans, _dragCenter ?? _center(chosen))],
                    )
                  : null,
              onHorizontalDragCancel: enabled ? () => _endDrag() : null,
              child: child,
            );

            Widget segment(int index, T value) {
              final content = Builder(
                builder: (context) => InkWell(
                  borderRadius: radius,
                  onTap: enabled ? () => widget.onChanged!(value) : null,
                  onLongPress: widget.onLongPress == null
                      ? null
                      : () => widget.onLongPress!(value, context),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: math.min(
                          _horizontalPadding,
                          spans[index].width * .20,
                        ),
                        vertical: 8,
                      ),
                      child: _SegmentContent(
                        label: widget.options[value]!,
                        icon: widget.icons[value],
                        style: textStyle,
                        color: !enabled
                            ? colors.onSurface.withValues(alpha: .38)
                            : index == highlighted
                            ? colors.onPrimaryContainer
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              );
              return SizedBox(
                key: widget.scrollable && index == selected
                    ? _selectedSegmentKey
                    : null,
                width: spans[index].width,
                child: Semantics(
                  button: true,
                  label: widget.icons.containsKey(value)
                      ? widget.options[value]
                      : null,
                  selected: value == widget.value,
                  inMutuallyExclusiveGroup: true,
                  enabled: enabled,
                  // Drag the selection itself. The rest of the track can scroll.
                  child:
                      widget.scrollable &&
                          enabled &&
                          chosen != null &&
                          index == selected
                      ? dragRegion(content, chosen)
                      : content,
                ),
              );
            }

            final segments = Stack(
              key: _trackKey,
              children: [
                if (indicator != null)
                  AnimatedPositioned(
                    duration:
                        center != null ||
                            _wasPaging ||
                            MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    left: indicator.left,
                    width: indicator.width,
                    top: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      key: _indicatorKey,
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: radius,
                        border: Border.all(
                          color: colors.primary.withValues(alpha: .24),
                        ),
                      ),
                    ),
                  ),
                Material(
                  type: MaterialType.transparency,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    textDirection: TextDirection.ltr,
                    children: [
                      for (final (index, value) in values.indexed)
                        segment(index, value),
                    ],
                  ),
                ),
              ],
            );

            final track = Align(
              alignment: widget.label == null
                  ? Alignment.center
                  : AlignmentDirectional.centerStart,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainer,
                  borderRadius: widget.trackBorderRadius ?? radius,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(trackPadding),
                  child: widget.scrollable || chosen == null
                      ? segments
                      : dragRegion(segments, chosen),
                ),
              ),
            );
            return widget.scrollable
                ? SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: widget.scrollPadding,
                    child: track,
                  )
                : track;
          },
        ),
      ],
    );
  }
}

class _SegmentContent extends StatelessWidget {
  const _SegmentContent({
    required this.label,
    required this.style,
    required this.color,
    this.icon,
  });

  final String label;
  final Widget? icon;
  final TextStyle? style;
  final Color color;

  @override
  Widget build(BuildContext context) => Center(
    child: switch (icon) {
      final symbol? => IconTheme.merge(
        data: IconThemeData(color: color, size: 22),
        child: symbol,
      ),
      null => Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: style?.copyWith(color: color),
      ),
    },
  );
}

double _measureLabel(
  BuildContext context,
  String label,
  TextStyle? style,
  TextDirection direction,
) {
  final painter = TextPainter(
    text: TextSpan(text: label, style: style),
    textDirection: direction,
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.maybeLocaleOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width.ceilToDouble();
  painter.dispose();
  return width;
}

typedef _SegmentSpan = ({double left, double width});

double _center(_SegmentSpan span) => span.left + span.width / 2;

double _centerAtPosition(List<_SegmentSpan> spans, double position) {
  final index = position.floor();
  final start = _center(spans[index]);
  final end = _center(spans[position.ceil()]);
  return start + (end - start) * (position - index);
}

int _indexAt(List<_SegmentSpan> spans, double center) {
  for (final (index, span) in spans.indexed) {
    if (center < span.left + span.width) return index;
  }
  return spans.length - 1;
}

_SegmentSpan _spanAt(List<_SegmentSpan> spans, double center) {
  for (var index = 1; index < spans.length; index++) {
    final right = spans[index];
    if (center > _center(right)) continue;
    final left = spans[index - 1];
    final fraction =
        ((center - _center(left)) / (_center(right) - _center(left))).clamp(
          0.0,
          1.0,
        );
    return (
      left: left.left + (right.left - left.left) * fraction,
      width: left.width + (right.width - left.width) * fraction,
    );
  }
  return spans.last;
}
