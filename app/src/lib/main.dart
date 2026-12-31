import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/dvizzh_app.dart';
import 'core/config/installed_build.dart';
import 'features/settings/presentation/app_theme_mode.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final (build, theme) = await (
    InstalledBuild.load(),
    AppThemeMode.load(),
  ).wait;
  runApp(
    ProviderScope(
      overrides: [
        installedBuildProvider.overrideWithValue(build),
        initialThemeProvider.overrideWithValue(theme),
      ],
      child: const DvizzhApp(),
    ),
  );
}
