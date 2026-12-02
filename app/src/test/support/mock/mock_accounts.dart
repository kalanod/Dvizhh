import 'package:dvizzh_app/core/network/api_client.dart';

import 'mock_api_adapter.dart';

class MockAccounts {
  MockAccounts() {
    _accounts['demo'] = (
      id: 'demo-user',
      password: 'demo12345',
      email: 'demo@example.com',
    );
    _accounts['maria'] = (id: 'friend', password: 'demo12345', email: null);
    profiles['demo-user'] = {
      'id': 'demo-user',
      'username': 'demo',
      'display_name': 'Демо-пользователь',
      'city': 'Санкт-Петербург',
    };
    profiles['friend'] = {
      'id': 'friend',
      'username': 'maria',
      'display_name': 'Мария',
      'city': 'Санкт-Петербург',
    };
    profiles['alternate'] = {
      'id': 'alternate',
      'username': 'alex',
      'display_name': 'Алексей',
    };
  }

  final _accounts = <String, ({String id, String password, String? email})>{};
  final _sessions = <String, ({String id, String access})>{};
  final profiles = <String, Json>{};
  int _nextSession = 0;

  String? userId(Map<String, dynamic> headers) {
    final authorization = headers['authorization'] as String?;
    if (authorization == null) return null;
    for (final session in _sessions.values) {
      if (authorization == 'Bearer ${session.access}') return session.id;
    }
    return null;
  }

  Json _issue(String id) {
    final number = ++_nextSession;
    final access = 'mock-access-$number';
    final refresh = 'mock-refresh-$number';
    _sessions[refresh] = (id: id, access: access);
    return {
      'access_token': access,
      'refresh_token': refresh,
      'expires_in': 900,
    };
  }

  MockResponse? handle(
    String method,
    List<String> path,
    Json data,
    Map<String, dynamic> headers,
  ) {
    switch ((method, path)) {
      case ('POST', ['auth', 'register']):
        final username = data['username'] as String;
        final email = data['email'] as String?;
        if (_accounts.containsKey(username) ||
            (email != null &&
                _accounts.values.any((entry) => entry.email == email))) {
          return reply({'detail': 'Этот никнейм или почта уже заняты.'}, 409);
        }
        final id = 'user-${_accounts.length + 1}';
        _accounts[username] = (
          id: id,
          password: data['password'] as String,
          email: email,
        );
        return reply({'id': id, 'username': username, 'email': email}, 201);
      case ('POST', ['auth', 'mobile', 'login']):
        final login = data['login'];
        for (final entry in _accounts.entries) {
          if ((entry.key == login || entry.value.email == login) &&
              entry.value.password == data['password']) {
            return reply(_issue(entry.value.id));
          }
        }
        return reply({'detail': 'Проверьте никнейм и пароль.'}, 401);
      case ('POST', ['auth', 'mobile', 'refresh']):
        final session = _sessions.remove(data['refresh_token']);
        return session == null
            ? reply({'detail': 'Сессия истекла.'}, 401)
            : reply(_issue(session.id));
      case ('GET', ['auth', 'me']):
        final uid = userId(headers);
        for (final entry in _accounts.entries) {
          if (entry.value.id == uid) {
            return reply({
              'id': uid,
              'username': entry.key,
              'email': entry.value.email,
              'role': 'user',
            });
          }
        }
        return reply({'detail': 'Требуется вход.'}, 401);
      case ('POST', ['auth', 'mobile', 'logout']):
        _sessions.remove(data['refresh_token']);
        return reply(null, 204);
      case ('POST', ['users']):
        final id = data['id'] as String;
        if (userId(headers) != id) {
          return reply({'detail': 'Требуется вход под своим аккаунтом.'}, 401);
        }
        if (profiles.containsKey(id)) {
          return reply({'detail': 'Профиль уже существует.'}, 409);
        }
        profiles[id] = data;
        return reply(data, 201);
      case ('GET', ['users', final id]):
        return profiles.containsKey(id) ? reply(profiles[id]) : missing();
      case ('PATCH', ['users', final id]) when profiles.containsKey(id):
        profiles[id] = {...profiles[id]!, ...data};
        return reply(profiles[id]);
      default:
        return null;
    }
  }
}
