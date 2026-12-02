import 'package:material_ui/material_ui.dart';

abstract final class AppTheme {
  static const _brandColor = Color(0xFF3E2CA0);
  static final _colors = ColorScheme.fromSeed(seedColor: _brandColor).copyWith(
    surface: const Color(0xFFFFFCF8),
    surfaceContainer: const Color(0xFFF2EEF6),
  );

  static final light = ThemeData(
    colorScheme: _colors,
    scaffoldBackgroundColor: const Color(0xFFFAF7F4),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: _colors.surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(20)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide(color: _colors.outlineVariant),
      ),
    ),
  );
}
