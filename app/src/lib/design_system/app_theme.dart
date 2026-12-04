import 'package:material_ui/material_ui.dart';

abstract final class AppTheme {
  static const _brandColor = Color(0xFF3E2CA0);

  static final light = _build(
    ColorScheme.fromSeed(seedColor: _brandColor).copyWith(
      surface: const Color(0xFFFFFCF8),
      surfaceContainer: const Color(0xFFF2EEF6),
    ),
    scaffoldBackground: const Color(0xFFFAF7F4),
  );

  static final dark = _build(
    ColorScheme.fromSeed(
      seedColor: _brandColor,
      brightness: Brightness.dark,
    ).copyWith(
      surface: const Color(0xFF17151E),
      surfaceContainer: const Color(0xFF24212E),
    ),
    scaffoldBackground: const Color(0xFF111016),
  );

  static ThemeData _build(
    ColorScheme colors, {
    required Color scaffoldBackground,
  }) {
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(20),
    );
    return ThemeData(
      colorScheme: colors,
      scaffoldBackgroundColor: scaffoldBackground,
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: colors.surface,
        border: inputBorder,
        enabledBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: colors.outlineVariant),
        ),
      ),
    );
  }
}
