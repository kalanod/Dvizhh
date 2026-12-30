import 'dart:io';

import 'package:dio/dio.dart';

import '../../../core/config/installed_build.dart';
import '../domain/app_update.dart';

String _apkPath(int build) => '/updates/android/$build.apk';

AppUpdate decodeRelease(Object? data) {
  if (data
      case {
        'platform': 'android',
        'channel': 'beta',
        'version': final String version,
        'latest_build': final int build,
        'minimum_build': final int minimum,
        'size_bytes': final int size,
        'sha256': final String sha256,
        'download_url': final String path,
        'release_notes': final List notes,
      }
      when build > 0 &&
          build <= 2100000000 &&
          minimum > 0 &&
          minimum <= build &&
          version.length <= 40 &&
          RegExp(r'^\d+\.\d+\.\d+$').hasMatch(version) &&
          path == _apkPath(build) &&
          size > 0 &&
          size <= 512 * 1024 * 1024 &&
          RegExp(r'^[a-f0-9]{64}$').hasMatch(sha256) &&
          notes.length <= 12 &&
          notes.every(
            (note) =>
                note is String && note.isNotEmpty && note.runes.length <= 256,
          )) {
    return AppUpdate(
      version: version,
      build: build,
      minimumBuild: minimum,
      size: size,
      sha256: sha256,
      notes: List<String>.unmodifiable(notes),
    );
  }
  throw const FormatException('Некорректное описание обновления');
}

class DirectUpdateRepository implements UpdateRepository {
  DirectUpdateRepository(this._dio, this._directory);

  final Dio _dio;
  final String _directory;
  final _cancel = CancelToken();

  void dispose() => _cancel.cancel();

  @override
  Future<AppUpdate?> check() async {
    final response = await _dio.get<dynamic>(
      '/updates/v1/check',
      options: Options(
        receiveTimeout: const Duration(seconds: 5),
        followRedirects: false,
      ),
      cancelToken: _cancel,
    );
    if (response.statusCode == 204) return null;
    if (response.statusCode != 200) throw const FormatException();
    return decodeRelease(response.data);
  }

  @override
  Future<void> download(
    AppUpdate release,
    void Function(double) progress,
  ) async {
    // Never use a server-supplied host or forward the user's bearer token.
    final response = await _dio.get<ResponseBody>(
      _apkPath(release.build),
      options: Options(
        responseType: ResponseType.stream,
        followRedirects: false,
        validateStatus: (status) => status == 200,
      ),
      cancelToken: _cancel,
    );
    final partial = File('$_directory/update.apk.part');
    var received = 0;
    var lastPercent = -1;
    try {
      final output = await partial.open(mode: FileMode.write);
      try {
        await for (final chunk in response.data!.stream) {
          received += chunk.length;
          if (received > release.size) throw const FormatException();
          await output.writeFrom(chunk);
          final percent = received * 100 ~/ release.size;
          if (lastPercent != percent) {
            progress(received / release.size);
            lastPercent = percent;
          }
        }
      } finally {
        await output.close();
      }
      if (received != release.size) throw const FormatException();
      await partial.rename('$_directory/update.apk');
    } catch (_) {
      if (await partial.exists()) await partial.delete();
      rethrow;
    }
  }

  @override
  Future<InstallResult> install(AppUpdate release) async {
    // Android verifies the digest, APK identity and signing certificate.
    final result = await InstalledBuild.bridge.invokeMethod<String>('install', {
      'build': release.build,
      'size': release.size,
      'sha256': release.sha256,
    });
    return switch (result) {
      'permission' => InstallResult.permission,
      'started' => InstallResult.started,
      _ => throw const FormatException(),
    };
  }
}
