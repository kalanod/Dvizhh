import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/network/api_providers.dart';
import '../design_system/app_theme.dart';
import '../features/auth/presentation/session_provider.dart';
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
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('ru')],
    );
  }
}
