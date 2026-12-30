import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The choice applies to an installation, independently of account changes.
class SkippedBuildStore {
  SkippedBuildStore(Uri origin, String channel)
    : _key = 'dvizzh.updates.skipped.${origin.origin}.$channel';

  static const _storage = FlutterSecureStorage();
  final String _key;

  Future<int?> read() async =>
      int.tryParse(await _storage.read(key: _key) ?? '');

  Future<void> write(int build) => _storage.write(key: _key, value: '$build');
}
