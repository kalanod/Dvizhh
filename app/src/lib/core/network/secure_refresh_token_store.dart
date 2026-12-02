import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'mobile_session.dart';

class SecureRefreshTokenStore implements RefreshTokenStore {
  SecureRefreshTokenStore(Uri origin)
    : _key = 'dvizzh.refresh.${origin.origin}';

  final String _key;
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String? token) => token == null
      ? _storage.delete(key: _key)
      : _storage.write(key: _key, value: token);
}
