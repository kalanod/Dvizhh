import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_providers.dart';
import '../data/api_auth_repository.dart';
import '../domain/account.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return ApiAuthRepository(
    ref.watch(apiClientProvider),
    ref.watch(mobileSessionProvider),
  );
});

final sessionProvider = AsyncNotifierProvider<Session, Account?>(Session.new);

class Session extends AsyncNotifier<Account?> {
  @override
  Future<Account?> build() {
    final session = ref.watch(mobileSessionProvider);
    final revoked = session.revoked.listen((generation) {
      if (ref.mounted && generation == session.generation) {
        state = const AsyncData(null);
      }
    });
    ref.onDispose(revoked.cancel);
    return ref.watch(authRepositoryProvider).currentAccount();
  }

  Future<void> login(String name, String password) async {
    final account = await ref
        .read(authRepositoryProvider)
        .login(name, password);
    if (ref.mounted) state = AsyncData(account);
  }

  Future<void> register(
    String name,
    String password,
    String displayName,
    String? email,
  ) async {
    final account = await ref
        .read(authRepositoryProvider)
        .register(
          username: name,
          password: password,
          displayName: displayName,
          email: email,
        );
    if (ref.mounted) state = AsyncData(account);
  }

  Future<void> logout() async {
    await ref.read(authRepositoryProvider).logout();
    if (ref.mounted) state = const AsyncData(null);
  }
}
