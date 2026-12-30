import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/dvizzh_app.dart';
import 'core/config/installed_build.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final build = await InstalledBuild.load();
  runApp(
    ProviderScope(
      overrides: [installedBuildProvider.overrideWithValue(build)],
      child: const DvizzhApp(),
    ),
  );
}
