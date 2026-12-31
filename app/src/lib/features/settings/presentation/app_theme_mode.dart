import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

final initialThemeProvider = Provider<ThemeMode>((_) => ThemeMode.system);

final appThemeModeProvider = NotifierProvider<AppThemeMode, ThemeMode>(
  AppThemeMode.new,
);

class AppThemeMode extends Notifier<ThemeMode> {
  static const _storage = FlutterSecureStorage();
  static const _key = 'dvizzh.settings.theme';
  Future<void> _pending = Future.value();

  static Future<ThemeMode> load() async {
    try {
      final saved = await _storage.read(key: _key);
      return ThemeMode.values.firstWhere(
        (mode) => mode.name == saved,
        orElse: () => ThemeMode.system,
      );
    } on PlatformException {
      return ThemeMode.system;
    } on MissingPluginException {
      return ThemeMode.system;
    }
  }

  @override
  ThemeMode build() => ref.watch(initialThemeProvider);

  Future<void> select(ThemeMode mode) {
    state = mode;
    // Keep rapid changes in the same order on disk and on screen.
    final save = _pending.then(
      (_) => _storage.write(key: _key, value: mode.name),
    );
    _pending = save.catchError((Object _) {});
    return save;
  }
}
