import 'dart:async';

import 'api_client.dart';

abstract interface class RefreshTokenStore {
  Future<String?> read();
  Future<void> write(String? token);
}

class AccessGrant {
  AccessGrant(this.token, this.expiresAt);

  final String token;
  final DateTime expiresAt;
}

class MobileSession {
  MobileSession(this._auth, this._store);

  final ApiClient _auth;
  final RefreshTokenStore _store;
  final _revoked = StreamController<int>.broadcast();
  Future<void> _pending = Future.value();
  Future<AccessGrant?>? _refreshing;
  int? _refreshGeneration;
  AccessGrant? _access;
  String? _refreshToken;
  bool _loaded = false;
  int _generation = 0;

  int get generation => _generation;
  Stream<int> get revoked => _revoked.stream;

  void dispose() => unawaited(_revoked.close());

  Future<void> login(String login, String password) => _serialize(() async {
    final response = await _auth.request(
      '/auth/mobile/login',
      method: 'POST',
      body: {'login': login, 'password': password},
    ) as Json;
    await _save(response, newSession: true);
  });

  Future<void> logout() => _serialize(() async {
    final token = await _storedRefresh();
    if (token != null) {
      await _auth.request(
        '/auth/mobile/logout',
        method: 'POST',
        body: {'refresh_token': token},
      );
    }
    await _clear();
  });

  Future<AccessGrant?> access() async {
    final access = _access;
    if (access != null && access.expiresAt.isAfter(DateTime.now())) {
      return access;
    }
    return refreshAfter(access, generation);
  }

  Future<AccessGrant?> refreshAfter(AccessGrant? previous, int generation) {
    final running = _refreshing;
    if (running != null && _refreshGeneration == generation) return running;
    late final Future<AccessGrant?> refresh;
    refresh =
        _serialize(() async {
          if (generation != _generation) return null;
          // A preceding request may have already rotated this grant.
          if (!identical(previous, _access)) return _access;
          final token = await _storedRefresh();
          if (token == null) return null;
          final Json response;
          try {
            response = await _auth.request(
              '/auth/mobile/refresh',
              method: 'POST',
              body: {'refresh_token': token},
            ) as Json;
          } on ApiFailure catch (error) {
            if (error.status != 401) rethrow;
            await _clear();
            if (!_revoked.isClosed) _revoked.add(_generation);
            return null;
          }
          await _save(response);
          return _access;
        }).whenComplete(() {
          if (identical(_refreshing, refresh)) _refreshing = null;
        });
    _refreshing = refresh;
    _refreshGeneration = generation;
    return refresh;
  }

  Future<String?> _storedRefresh() async {
    if (!_loaded) {
      _refreshToken = await _store.read();
      _loaded = true;
    }
    return _refreshToken;
  }

  Future<void> _save(Json response, {bool newSession = false}) async {
    final access = AccessGrant(
      response['access_token'] as String,
      DateTime.now().add(Duration(seconds: response['expires_in'] as int)),
    );
    final refresh = response['refresh_token'] as String;
    if (newSession) {
      _generation++;
      _access = null;
    }
    _refreshToken = refresh;
    _loaded = true;
    await _store.write(refresh);
    _access = access;
  }

  Future<void> _clear() async {
    _generation++;
    _access = null;
    _refreshToken = null;
    _loaded = true;
    await _store.write(null);
  }

  // Login, logout and rotation must update the in-memory and stored session in order.
  Future<T> _serialize<T>(Future<T> Function() action) {
    final result = _pending.then((_) => action());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}
