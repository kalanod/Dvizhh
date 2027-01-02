import '../../../core/network/api_client.dart';
import '../domain/friends_repository.dart';
import '../domain/profile.dart';
import 'api_profile_repository.dart';

class ApiFriendsRepository implements FriendsRepository {
  const ApiFriendsRepository(this._api);
  final ApiClient _api;

  @override
  Future<FriendPreview> preview(String user) async {
    final data = await _api.request('/users/$user/friends/preview') as Json;
    return (
      people: decodeList(data['items'], decodeProfile),
      total: data['total'] as int,
    );
  }

  @override
  Future<List<Profile>> list(String user) async =>
      decodeList(await _api.request('/users/$user/friends'), decodeProfile);

  @override
  Future<List<Profile>> search(
    String user,
    String query, {
    required int offset,
    required int limit,
  }) async => decodeList(
    await _api.request(
      '/users/$user/friends/search',
      query: {'q': query, 'offset': offset, 'limit': limit},
    ),
    decodeProfile,
  );

  @override
  Future<List<FriendRequest>> requests(
    String user, {
    required bool incoming,
    required int offset,
    required int limit,
  }) async => decodeList(
    await _api.request(
      '/users/$user/friends/requests',
      query: {
        'direction': incoming ? 'incoming' : 'outgoing',
        'offset': offset,
        'limit': limit,
      },
    ),
    (data) => (
      profile: decodeProfile(data['user'] as Json),
      friendship: _decode(data['friendship'] as Json),
    ),
  );

  @override
  Future<Friendship?> relationship(String user, String other) async {
    final data = await _api.request('/users/$user/friends/$other') as Json?;
    return data == null ? null : _decode(data);
  }

  @override
  Future<void> request(String user, String other) async {
    await _api.request('/users/$user/friends/$other', method: 'PUT');
  }

  @override
  Future<void> respond(String user, String other, bool accept) async {
    await _api.request(
      '/users/$user/friends/$other',
      method: 'PATCH',
      body: {'accept': accept},
    );
  }

  @override
  Future<void> remove(String user, String other) async {
    await _api.request('/users/$user/friends/$other', method: 'DELETE');
  }

  Friendship _decode(Json data) => (
    status: data['status'] as String,
    senderId: data['requested_by_user_id'] as String,
  );
}
