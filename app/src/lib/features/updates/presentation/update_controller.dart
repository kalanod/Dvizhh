import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/installed_build.dart';
import '../../../core/network/api_providers.dart';
import '../data/skipped_build_store.dart';
import '../data/update_repository.dart';
import '../domain/app_update.dart';

final updateControllerProvider = Provider<UpdateController?>((ref) {
  final installed = ref.watch(installedBuildProvider);
  final directory = installed?.updateDirectory;
  if (installed == null || directory == null) return null;
  final transport = ref.watch(apiTransportProvider);
  final repository = DirectUpdateRepository(transport, directory);
  final controller = UpdateController(
    installed,
    repository,
    SkippedBuildStore(Uri.parse(transport.options.baseUrl), installed.channel),
  );
  ref.onDispose(() {
    controller.dispose();
    repository.dispose();
  });
  ref.listen(buildRejectedProvider, (_, rejected) {
    if (rejected) controller.requireUpgrade();
  });
  if (ref.read(buildRejectedProvider)) {
    controller.requireUpgrade();
  } else {
    unawaited(controller.check());
  }
  return controller;
});

enum UpdateStage { ready, downloading, verifying, permission, started, error }

class UpdateController extends ChangeNotifier {
  UpdateController(this.installed, this._repository, this._skippedBuild);

  final SkippedBuildStore _skippedBuild;

  final InstalledBuild installed;
  final UpdateRepository _repository;

  AppUpdate? release;
  UpdateStage stage = UpdateStage.ready;
  double progress = 0;
  bool checking = false;
  bool _closed = false;
  bool _rejected = false;
  int? _dismissed;
  DateTime? _lastCheck;

  bool get mandatory =>
      _rejected || (release?.requiredFor(installed.build) ?? false);
  bool get visible =>
      mandatory || (release != null && release!.build != _dismissed);
  bool get busy =>
      stage == UpdateStage.downloading || stage == UpdateStage.verifying;

  void requireUpgrade() {
    if (_rejected) return;
    _rejected = true;
    if (!busy &&
        !checking &&
        !(release?.requiredFor(installed.build) ?? false)) {
      // A previously dismissed build may already be incompatible too.
      release = null;
      stage = UpdateStage.ready;
      unawaited(check());
    } else {
      notifyListeners();
    }
  }

  void dismiss() {
    if (mandatory || busy) return;
    _dismissed = release?.build;
    notifyListeners();
  }

  Future<void> skip() async {
    final build = release?.build;
    if (build == null || mandatory || busy) return;
    dismiss();
    try {
      await _skippedBuild.write(build);
    } catch (_) {
      // The session dismissal still applies while storage is unavailable.
    }
  }

  void resume() {
    final last = _lastCheck;
    if (!visible &&
        (last == null ||
            DateTime.now().difference(last) >= const Duration(minutes: 15))) {
      unawaited(check());
    }
  }

  Future<void> check() async {
    if (checking || busy) return;
    checking = true;
    _lastCheck = DateTime.now();
    notifyListeners();
    try {
      final next = await _repository.check().timeout(
        const Duration(seconds: 6),
      );
      if (_closed) return;
      if (next != null &&
          next.build > installed.build &&
          !next.requiredFor(installed.build) &&
          !_rejected &&
          _dismissed != next.build) {
        try {
          if (await _skippedBuild.read().timeout(const Duration(seconds: 1)) ==
              next.build) {
            _dismissed = next.build;
          }
        } catch (_) {
          // A storage failure must not suppress a valid update offer.
        }
      }
      if (_closed) return;
      release = next != null && next.build > installed.build ? next : null;
      stage = UpdateStage.ready;
    } catch (_) {
      // A transport failure alone cannot force an upgrade.
    } finally {
      checking = false;
      if (!_closed) notifyListeners();
    }
  }

  Future<void> install() async {
    final update = release;
    if (update == null || checking || busy) return;
    try {
      if (stage != UpdateStage.permission && stage != UpdateStage.started) {
        stage = UpdateStage.downloading;
        progress = 0;
        notifyListeners();
        await _repository.download(update, (value) {
          if (_closed) return;
          progress = value;
          notifyListeners();
        });
        if (_closed) return;
      }
      stage = UpdateStage.verifying;
      notifyListeners();
      final result = await _repository.install(update);
      stage = result == InstallResult.permission
          ? UpdateStage.permission
          : UpdateStage.started;
    } catch (_) {
      stage = UpdateStage.error;
    }
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
