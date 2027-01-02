import '../../../core/network/api_client.dart';
import '../domain/profile.dart';

class ApiProfileRepository implements ProfileRepository {
  const ApiProfileRepository(this._api);
  final ApiClient _api;

  @override
  Future<Profile> get(String id) async =>
      decodeProfile(await _api.request('/users/$id') as Json);

  @override
  Future<Profile> update(
    String id, {
    required String displayName,
    String? bio,
    String? city,
  }) async => decodeProfile(
    await _api.request(
      '/users/$id',
      method: 'PATCH',
      body: {'display_name': displayName, 'bio': bio, 'city': city},
    ) as Json,
  );

  @override
  Future<Profile> setAvatar(String id, String? mediaId) async => decodeProfile(
    await _api.request(
      '/users/$id/avatar',
      method: 'PUT',
      body: {'media_id': mediaId},
    ) as Json,
  );
}

Profile decodeProfile(Json data) => (
  id: data['id'] as String,
  username: data['username'] as String,
  displayName: data['display_name'] as String,
  bio: data['bio'] as String?,
  avatarUrl: data['avatar_url'] as String?,
  city: data['city'] as String?,
  createdAt: DateTime.tryParse(data['created_at'] as String? ?? ''),
);
