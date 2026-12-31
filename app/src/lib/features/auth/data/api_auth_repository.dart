import '../../../core/network/api_client.dart';
import '../../../core/network/mobile_session.dart';
import '../domain/account.dart';

class ApiAuthRepository implements AuthRepository {
  const ApiAuthRepository(this._api, this._session);

  final ApiClient _api;
  final MobileSession _session;

  @override
  Future<Account?> currentAccount() async {
    if (await _session.access() == null) return null;
    try {
      final account = await _api.request('/auth/me') as Json;
      return (
        id: account['id'] as String,
        username: account['username'] as String,
        email: account['email'] as String?,
      );
    } on ApiFailure catch (error) {
      if (error.status == 401) return null;
      rethrow;
    }
  }

  @override
  Future<Account> login(String login, String password) async {
    await _session.login(login.trim().toLowerCase(), password);
    final account = await currentAccount();
    if (account == null) throw const ApiFailure('Не удалось начать сессию.');
    return account;
  }

  @override
  Future<Account> register({
    required String username,
    required String password,
    required String displayName,
    String? email,
  }) async {
    username = username.trim().toLowerCase();
    ApiFailure? conflict;
    try {
      await _api.request(
        '/auth/register',
        method: 'POST',
        authenticated: false,
        body: {
          'username': username,
          'password': password,
          'email': email?.trim().toLowerCase(),
        },
      );
    } on ApiFailure catch (error) {
      if (error.status != 409) rethrow;
      conflict = error;
    }
    final Account account;
    try {
      account = await login(username, password);
    } on ApiFailure {
      if (conflict != null) throw conflict;
      rethrow;
    }
    if (account.username != username) {
      await _session.logout();
      throw const ApiFailure('Не удалось подтвердить аккаунт.');
    }
    try {
      await _api.request('/users/${account.id}');
    } on ApiFailure catch (error) {
      if (error.status != 404) rethrow;
      try {
        await _api.request(
          '/users',
          method: 'POST',
          body: {
            'id': account.id,
            'username': account.username,
            'display_name': displayName.trim(),
          },
        );
      } on ApiFailure catch (error) {
        if (error.status != 409) rethrow;
        await _api.request('/users/${account.id}');
      }
    }
    return account;
  }

  @override
  Future<void> logout() => _session.logout();
}
