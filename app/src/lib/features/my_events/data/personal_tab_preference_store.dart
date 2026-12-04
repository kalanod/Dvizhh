import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/my_events_repository.dart';

class PersonalTabPreferenceStore {
  const PersonalTabPreferenceStore();

  static const _storage = FlutterSecureStorage();

  String _key(String userId) => 'dvizzh.my_events.default_tab.$userId';

  Future<PersonalEventList> read(String userId) async {
    final name = await _storage.read(key: _key(userId));
    return PersonalEventList.values.firstWhere(
      (list) => list.name == name,
      orElse: () => PersonalEventList.favorites,
    );
  }

  Future<void> write(String userId, PersonalEventList list) =>
      _storage.write(key: _key(userId), value: list.name);
}
