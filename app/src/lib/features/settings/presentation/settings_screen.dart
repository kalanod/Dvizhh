import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../core/config/installed_build.dart';
import '../../../design_system/action_button.dart';
import '../../../design_system/app_segmented_control.dart';
import '../../auth/presentation/session_provider.dart';
import 'app_theme_mode.dart';

final _versionProvider = FutureProvider((ref) async {
  final build = ref.watch(installedBuildProvider);
  if (build != null) return '${build.version} (${build.build})';
  final info = await PackageInfo.fromPlatform();
  return info.buildNumber.isEmpty
      ? info.version
      : '${info.version} (${info.buildNumber})';
});

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mode = ref.watch(appThemeModeProvider);
    final version = ref.watch(_versionProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Настройки'),
        backgroundColor: theme.scaffoldBackgroundColor,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                Material(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(24),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 16,
                      children: [
                        Row(
                          spacing: 10,
                          children: [
                            Icon(switch (mode) {
                              ThemeMode.system => Icons.brightness_auto_rounded,
                              ThemeMode.light => Icons.light_mode_rounded,
                              ThemeMode.dark => Icons.dark_mode_rounded,
                            }, color: colors.primary),
                            Expanded(
                              child: Text(
                                'Тема приложения',
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                        AppSegmentedControl<ThemeMode>(
                          options: const {
                            ThemeMode.system: 'Система',
                            ThemeMode.light: 'Светлая',
                            ThemeMode.dark: 'Тёмная',
                          },
                          value: mode,
                          onChanged: (value) async {
                            try {
                              await ref
                                  .read(appThemeModeProvider.notifier)
                                  .select(value);
                            } catch (_) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Тема применена, но сохранить её не удалось.',
                                    ),
                                  ),
                                );
                              }
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Material(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(24),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.asset(
                        'assets/icons/dvizzh.png',
                        width: 42,
                        height: 42,
                        excludeFromSemantics: true,
                      ),
                    ),
                    title: Text('Движж', style: theme.textTheme.titleMedium),
                    subtitle: Text(
                      version.when(
                        data: (value) => 'Версия $value',
                        loading: () => 'Версия…',
                        error: (_, _) => 'Версия недоступна',
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                FilledButtonTheme(
                  data: FilledButtonThemeData(
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.errorContainer.withValues(
                        alpha: .55,
                      ),
                      foregroundColor: colors.error,
                      minimumSize: const Size(0, 52),
                    ),
                  ),
                  child: ActionButton(
                    label: 'Выйти',
                    action: ref.read(sessionProvider.notifier).logout,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
