import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/network/api_providers.dart';
import '../design_system/app_theme.dart';
import '../features/auth/presentation/session_provider.dart';
import '../features/settings/presentation/app_theme_mode.dart';
import '../features/updates/presentation/update_gate.dart';
import 'app_router.dart';

class DvizzhApp extends ConsumerWidget {
  const DvizzhApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(sessionProvider.select((session) => session.value?.id), (_, _) {
      ref.invalidate(apiImageProvider);
      final cache = PaintingBinding.instance.imageCache;
      cache.clear();
      cache.clearLiveImages();
    });
    return MaterialApp.router(
      title: 'Движж',
      debugShowCheckedModeBanner: false,
      routerConfig: ref.watch(appRouterProvider),
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ref.watch(appThemeModeProvider),
      // Change native map styling and marker artwork in a single frame.
      themeAnimationStyle: AnimationStyle.noAnimation,
      builder: (context, child) {
        final brightness = Theme.of(context).brightness;
        final icons = brightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: icons,
            statusBarBrightness: brightness,
            systemStatusBarContrastEnforced: false,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarIconBrightness: icons,
            systemNavigationBarContrastEnforced: false,
          ),
          child: UpdateGate(child: child!),
        );
      },
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('ru')],
    );
  }
}
