typedef Profile = ({
  String id,
  String username,
  String displayName,
  String? bio,
  String? avatarUrl,
  String? city,
  DateTime? createdAt,
});

abstract interface class ProfileRepository {
  Future<Profile> get(String id);
  Future<Profile> update(
    String id, {
    required String displayName,
    String? bio,
    String? city,
  });
  Future<Profile> setAvatar(String id, String? mediaId);
}
