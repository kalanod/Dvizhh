import 'package:dvizzh_app/core/network/mobile_session.dart';

class MemoryRefreshTokenStore implements RefreshTokenStore {
  String? _token;

  @override
  Future<String?> read() async => _token;

  @override
  Future<void> write(String? token) async {
    _token = token;
  }
}
