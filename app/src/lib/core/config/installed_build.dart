import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final installedBuildProvider = Provider<InstalledBuild?>((_) => null);

class InstalledBuild {
  const InstalledBuild({
    required this.version,
    required this.build,
    required this.channel,
    this.updateDirectory,
  });

  final String version;
  final int build;
  final String channel;
  final String? updateDirectory;

  static const bridge = MethodChannel('dvizzh/updates');

  static Future<InstalledBuild?> load() async {
    if (defaultTargetPlatform != TargetPlatform.android) return null;
    final Map<String, dynamic>? info;
    try {
      info = await bridge.invokeMapMethod<String, dynamic>('info');
    } on MissingPluginException {
      // A hot restart can still be using the previous Android host.
      return null;
    } on PlatformException {
      return null;
    }
    if (info == null) return null;
    final flavor = info['flavor'] as String;
    final direct =
        kReleaseMode && flavor == 'direct' && info['canInstall'] == true;
    return InstalledBuild(
      version: info['version'] as String,
      build: info['build'] as int,
      channel: direct ? 'beta' : (kReleaseMode ? flavor : 'dev'),
      updateDirectory: direct ? info['directory'] as String : null,
    );
  }

  Map<String, String> get headers => {
    'X-Dvizh-Client': 'flutter',
    'X-Dvizh-Platform': 'android',
    'X-Dvizh-Version': version,
    'X-Dvizh-Build': build.toString(),
    'X-Dvizh-Channel': channel,
  };
}
