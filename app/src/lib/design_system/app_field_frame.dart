import 'package:material_ui/material_ui.dart';

class AppFieldFrame extends StatefulWidget {
  const AppFieldFrame({
    super.key,
    required this.enabled,
    required this.child,
    this.hasError = false,
  });

  final bool enabled, hasError;
  final Widget child;

  static const spacing = 12.0;

  static const decoration = InputDecoration(
    filled: false,
    border: InputBorder.none,
    enabledBorder: InputBorder.none,
    contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 3),
    floatingLabelAlignment: FloatingLabelAlignment.start,
  );

  @override
  State<AppFieldFrame> createState() => _AppFieldFrameState();
}

class _AppFieldFrameState extends State<AppFieldFrame> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(20);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (value) => setState(() => _focused = value),
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          boxShadow: widget.hasError
              ? [
                  BoxShadow(
                    color: colors.error.withValues(alpha: .28),
                    offset: const Offset(0, 7),
                    blurRadius: 14,
                    spreadRadius: -5,
                  ),
                ]
              : const [],
          color: widget.enabled ? colors.surface : colors.surfaceContainer,
          borderRadius: radius,
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: widget.hasError
                ? colors.error
                : widget.enabled && _focused
                ? colors.primary
                : colors.outlineVariant,
          ),
        ),
        child: widget.child,
      ),
    );
  }
}
