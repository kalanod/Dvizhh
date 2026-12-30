class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.build,
    required this.minimumBuild,
    required this.size,
    required this.sha256,
    required this.notes,
  });

  final String version;
  final int build;
  final int minimumBuild;
  final int size;
  final String sha256;
  final List<String> notes;

  bool requiredFor(int installed) => installed < minimumBuild;
}

enum InstallResult { permission, started }

abstract interface class UpdateRepository {
  Future<AppUpdate?> check();
  Future<void> download(AppUpdate release, void Function(double) progress);
  Future<InstallResult> install(AppUpdate release);
}
