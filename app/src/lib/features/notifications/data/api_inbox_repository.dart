import '../../../core/network/api_client.dart';
import '../../events/data/event_dto.dart';
import '../domain/inbox_repository.dart';

class ApiInboxRepository implements InboxRepository {
  const ApiInboxRepository(this._api);
  final ApiClient _api;

  @override
  Future<List<EventNotification>> notifications(
    String userId, {
    required int offset,
    required int limit,
  }) async => decodeList(
    await _api.request(
      '/users/$userId/notifications',
      query: {'offset': offset, 'limit': limit},
    ),
    (data) => (
      id: data['id'] as String,
      eventId: data['event_id'] as String,
      title: (data['payload'] as Json?)?['title'] as String? ?? 'Событие',
      kind: data['kind'] as String,
      read: data['read_at'] != null,
      createdAt: DateTime.parse(data['created_at'] as String),
    ),
  );

  @override
  Future<List<InvitationCard>> incoming(
    String userId, {
    required int offset,
    required int limit,
  }) async => decodeList(
    await _api.request(
      '/users/$userId/invitations',
      query: {'offset': offset, 'limit': limit},
    ),
    (data) => (
      invitation: _decode(data['invitation'] as Json),
      event: decodeEvent(data['event'] as Json),
    ),
  );

  @override
  Future<List<Invitation>> sent(
    String eventId,
    String actorId, {
    required int offset,
    required int limit,
  }) async => decodeList(
    await _api.request(
      '/events/$eventId/invitations',
      query: {'actor_id': actorId, 'offset': offset, 'limit': limit},
    ),
    _decode,
  );

  @override
  Future<void> read(String userId, String id) async {
    await _api.request('/users/$userId/notifications/$id/read', method: 'PUT');
  }

  @override
  Future<void> invite(String eventId, String actorId, String inviteeId) async {
    await _api.request(
      '/events/$eventId/invitations',
      method: 'POST',
      body: {'actor_id': actorId, 'invitee_id': inviteeId},
    );
  }

  @override
  Future<void> respond(String id, String userId, bool accept) async {
    await _api.request(
      '/invitations/$id',
      method: 'PATCH',
      body: {'user_id': userId, 'accept': accept},
    );
  }

  @override
  Future<void> revoke(String id, String actorId) async {
    await _api.request(
      '/invitations/$id',
      method: 'DELETE',
      query: {'actor_id': actorId},
    );
  }

  Invitation _decode(Json data) => (
    id: data['id'] as String,
    inviteeId: data['invitee_user_id'] as String,
    inviteeName: data['invitee_name'] as String?,
    status: data['status'] as String,
    message: data['message'] as String?,
  );
}
