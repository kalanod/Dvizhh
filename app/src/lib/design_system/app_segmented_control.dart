import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

class AppSegmentedControl<T extends Object> extends StatefulWidget {
  const AppSegmentedControl({
    super.key,
    this.label,
    required this.options,
    required this.value,
    required this.onChanged,
  }) : assert(options.length >= 2 && options.length <= 3);

  final String? label;
  final Map<T, String> options;
  final T value;
  final ValueChanged<T>? onChanged;

  @override
  State<AppSegmentedControl<T>> createState() => _AppSegmentedControlState<T>();
}

class _AppSegmentedControlState<T extends Object>
    extends State<AppSegmentedControl<T>> {
  double? _dragStart;
  double? _dragPosition;

  @override
  void didUpdateWidget(covariant AppSegmentedControl<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onChanged == null || widget.value != oldWidget.value) {
      _dragStart = null;
      _dragPosition = null;
    }
  }

  void _endDrag([T? choice]) {
    setState(() {
      _dragStart = null;
      _dragPosition = null;
    });
    if (choice != null && choice != widget.value) {
      widget.onChanged?.call(choice);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final enabled = widget.onChanged != null;
    final values = widget.options.keys.toList(growable: false);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final last = values.length - 1;
    int fromVisual(int index) => rtl ? last - index : index;
    final selected = fromVisual(values.indexOf(widget.value));
    assert(widget.options.containsKey(widget.value));
    const trackPadding = 4.0;
    final radius = BorderRadius.circular(20);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.label case final label?)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 8, bottom: 6),
            child: Text(label, style: theme.textTheme.labelLarge),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainer,
            borderRadius: radius,
          ),
          child: Padding(
            padding: const EdgeInsets.all(trackPadding),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth / values.length;
                final position = _dragPosition ?? selected.toDouble();
                final highlighted = fromVisual(position.round());
                return GestureDetector(
                  excludeFromSemantics: true,
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  onHorizontalDragStart: enabled
                      ? (details) => setState(() {
                          _dragStart = details.localPosition.dx;
                          _dragPosition = selected.toDouble();
                        })
                      : null,
                  onHorizontalDragUpdate: enabled
                      ? (details) {
                          if (_dragStart case final start?) {
                            setState(() {
                              _dragPosition =
                                  (selected +
                                          (details.localPosition.dx - start) /
                                              width)
                                      .clamp(0, last)
                                      .toDouble();
                            });
                          }
                        }
                      : null,
                  onHorizontalDragEnd: enabled
                      ? (_) => _endDrag(
                          values[fromVisual(
                            (_dragPosition ?? selected).round(),
                          )],
                        )
                      : null,
                  onHorizontalDragCancel: enabled ? () => _endDrag() : null,
                  child: Stack(
                    children: [
                      AnimatedPositioned(
                        duration:
                            _dragPosition != null ||
                                MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 230),
                        curve: Curves.easeOutCubic,
                        left: width * position,
                        width: width,
                        top: 0,
                        bottom: 0,
                        child: DecoratedBox(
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
                          children: [
                            for (final (index, value) in values.indexed)
                              Expanded(
                                child: Semantics(
                                  button: true,
                                  selected: value == widget.value,
                                  inMutuallyExclusiveGroup: true,
                                  enabled: enabled,
                                  child: InkWell(
                                    borderRadius: radius,
                                    onTap: enabled
                                        ? () => widget.onChanged!(value)
                                        : null,
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minHeight: 48,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 8,
                                        ),
                                        child: Center(
                                          child: Text(
                                            widget.options[value]!,
                                            textAlign: TextAlign.center,
                                            style: theme.textTheme.labelLarge
                                                ?.copyWith(
                                                  color: !enabled
                                                      ? colors.onSurface
                                                            .withValues(
                                                              alpha: .38,
                                                            )
                                                      : index == highlighted
                                                      ? colors
                                                            .onPrimaryContainer
                                                      : colors.onSurfaceVariant,
                                                ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
