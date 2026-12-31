import 'package:material_ui/material_ui.dart';

import 'app_field_frame.dart';

enum AppFieldLabel { floating, placeholder }

class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    required this.controller,
    required this.label,
    this.focusNode,
    this.large = false,
    this.errorText,
    this.highlightError = false,
    this.autofillHints,
    this.enableSuggestions = true,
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
    this.helperText,
    this.inputFeedback,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool large, enableSuggestions, highlightError;
  final String? errorText;
  final Iterable<String>? autofillHints;
  final String label;
  final AppFieldLabel labelMode;
  final bool enabled, autocorrect, obscureText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final int? maxLength;
  final int maxLines;
  final Widget? suffixIcon;
  final FormFieldValidator<String>? validator;
  final String? helperText, inputFeedback;
  final ValueChanged<String>? onChanged, onSubmitted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final floating = labelMode == AppFieldLabel.floating;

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

    final field = AppFieldFrame(
      hasError: highlightError || errorText != null,
      enabled: enabled,
      child: Semantics(
        label: floating ? null : label,
        child: TextFormField(
          controller: controller,
          focusNode: focusNode,
          enabled: enabled,
          autocorrect: autocorrect,
          enableSuggestions: enableSuggestions,
          autofillHints: autofillHints,
          style: large ? theme.textTheme.titleMedium : null,
          obscureText: obscureText,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          maxLength: maxLength,
          maxLines: maxLines,
          validator: validator,
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          onChanged: onChanged,
          onFieldSubmitted: onSubmitted,
          decoration: AppFieldFrame.decoration.copyWith(
            contentPadding: large
                ? const EdgeInsets.symmetric(horizontal: 18, vertical: 12)
                : null,
            labelText: floating ? label : null,
            hint: floating ? null : ExcludeSemantics(child: Text(label)),
            counterText: maxLines == 1 ? '' : null,
            suffixIcon: suffixIcon,
            helperText: inputFeedback == null ? helperText : null,
            helper: inputFeedback == null ? null : errorMessage(inputFeedback!),
            errorMaxLines: 5,
          ),
          errorBuilder: (_, error) => errorMessage(error),
        ),
      ),
    );
    if (!large && errorText == null) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        field,
        AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 160),
          alignment: Alignment.topLeft,
          child: errorText == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
                  child: errorMessage(errorText!),
                ),
        ),
      ],
    );
  }
}
