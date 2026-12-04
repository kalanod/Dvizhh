typedef Account = ({String id, String username, String? email});

abstract interface class AuthRepository {
  Future<Account?> currentAccount();
  Future<Account> login(String login, String password);
  Future<Account> register({
    required String username,
    required String password,
    required String displayName,
    String? email,
  });
  Future<void> logout();
}
