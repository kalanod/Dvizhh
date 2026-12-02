import 'package:material_ui/material_ui.dart';

enum AppFieldLabel { floating, placeholder }

class AppTextField extends StatefulWidget {
  const AppTextField({
    super.key,
    required this.controller,
    required this.label,
    this.labelMode = AppFieldLabel.floating,
    this.enabled = true,
    this.autocorrect = true,
    this.obscureText = false,
    this.keyboardType,
    this.textInputAction,
    this.maxLength,
    this.maxLines = 1,
    this.suffixIcon,
    this.validator,
    this.inputFeedback,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final AppFieldLabel labelMode;
  final bool enabled, autocorrect, obscureText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final int? maxLength;
  final int maxLines;
  final Widget? suffixIcon;
  final FormFieldValidator<String>? validator;
  final String? inputFeedback;
  final ValueChanged<String>? onChanged, onSubmitted;

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final focused = widget.enabled && _focused;
    final floating = widget.labelMode == AppFieldLabel.floating;

    Widget errorMessage(String message) => Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Icon(Icons.error_outline, size: 15, color: colors.error),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
            ),
          ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (value) => setState(() => _focused = value),
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: widget.enabled ? colors.surface : colors.surfaceContainer,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: focused ? colors.primary : colors.outlineVariant,
            ),
          ),
          padding: const EdgeInsets.fromLTRB(2, 4, 2, 5),
          child: Semantics(
            label: floating ? null : widget.label,
            child: TextFormField(
              controller: widget.controller,
              enabled: widget.enabled,
              autocorrect: widget.autocorrect,
              obscureText: widget.obscureText,
              keyboardType: widget.keyboardType,
              textInputAction: widget.textInputAction,
              maxLength: widget.maxLength,
              maxLines: widget.maxLines,
              validator: widget.validator,
              autovalidateMode: AutovalidateMode.onUserInteractionIfError,
              onChanged: widget.onChanged,
              onFieldSubmitted: widget.onSubmitted,
              decoration: InputDecoration(
                labelText: floating ? widget.label : null,
                floatingLabelAlignment: FloatingLabelAlignment.start,
                hint: floating
                    ? null
                    : ExcludeSemantics(child: Text(widget.label)),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                suffixIcon: widget.suffixIcon,
                helper: widget.inputFeedback == null
                    ? null
                    : errorMessage(widget.inputFeedback!),
                errorMaxLines: 5,
              ),
              errorBuilder: (_, error) => errorMessage(error),
            ),
          ),
        ),
      ),
    );
  }
}
