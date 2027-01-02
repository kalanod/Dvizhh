import '../../../core/network/api_client.dart';
import '../../profile/data/api_profile_repository.dart';
import '../domain/event.dart';
import '../domain/participation.dart';
import '../domain/event_editor.dart';
import 'event_dto.dart';

class ApiEventEditorRepository implements EventEditorRepository {
  const ApiEventEditorRepository(this._api);
  final ApiClient _api;

  @override
  Future<Event> createDraft(String actorId, EventInput input) => _event(
    '/events/drafts',
    method: 'POST',
    body: {..._encode(input), 'organizer_id': actorId},
  );

  @override
  Future<Event> update(String eventId, String actorId, EventInput input) =>
      _event(
        '/events/$eventId',
        method: 'PUT',
        body: _encode(input),
        actorId: actorId,
      );

  @override
  Future<Event> publish(String eventId, String actorId) => _event(
    '/events/$eventId/publish',
    method: 'POST',
    body: {'actor_id': actorId},
  );

  @override
  Future<Event> cancel(String eventId, String actorId) => _event(
    '/events/$eventId/cancel',
    method: 'POST',
    body: {'actor_id': actorId},
  );

  @override
  Future<Event> setCover(String eventId, String actorId, String? mediaId) =>
      _event(
        '/events/$eventId/cover',
        method: 'PUT',
        body: {'media_id': mediaId},
        actorId: actorId,
      );

  Future<Event> _event(
    String path, {
    required String method,
    required Json body,
    String? actorId,
  }) async => decodeEvent(
    await _api.request(
      path,
      method: method,
      body: body,
      query: actorId == null ? null : {'actor_id': actorId},
    ) as Json,
  );

  @override
  Future<List<PlaceSuggestion>> suggest(String query) async => decodeList(
    await _api.request('/maps/suggest', query: {'text': query}),
    (value) => (
      title: value['title'] as String,
      subtitle: value['subtitle'] as String? ?? '',
      address: value['address'] as String? ?? '',
      uri: value['uri'] as String? ?? '',
    ),
  );

  @override
  Future<EventPlace> resolvePlace(String query, {String uri = ''}) async =>
      decodeEventPlace(
        await _api.request('/maps/geocode', query: {'query': query, 'uri': uri})
            as Json,
      );

  @override
  Future<List<EventParticipant>> participants(String id) async =>
      decodeList(await _api.request('/events/$id/participants'), (data) {
        final person = data['user'] as Json;
        final status = ParticipationStatus.fromId(data['status']);
        if (status == null) {
          throw const FormatException('Неизвестный статус участия.');
        }
        return (
          profile: decodeProfile(person),
          status: status,
          actions: {
            for (final action in ParticipantAction.values)
              if ((data['available_actions'] as List?)?.contains(action.id) ==
                  true)
                action,
          },
        );
      });

  @override
  Future<void> manageParticipant(
    String id,
    String userId,
    String actorId,
    ParticipantAction action,
  ) async {
    await _api.request(
      '/events/$id/participants/$userId',
      method: 'PATCH',
      body: {'actor_id': actorId, 'action': action.id},
    );
  }

  Json _encode(EventInput input) => {
    'title': input.title,
    'description': input.description,
    'tag_ids': input.tagIds,
    'starts_at': input.startsAt.toUtc().toIso8601String(),
    'ends_at': input.endsAt?.toUtc().toIso8601String(),
    'timezone': input.timezone,
    'is_all_day': input.allDay,
    'format': input.format,
    'location': switch (input.place) {
      null => null,
      final place => {
        'name': place.name,
        'city': place.city,
        'address_line': place.address,
        'latitude': place.latitude?.toStringAsFixed(6),
        'longitude': place.longitude?.toStringAsFixed(6),
      },
    },
    'capacity': input.capacity,
    'online_url': input.onlineUrl,
    'price': input.price,
    'participation_type': input.participationType.id,
  };
}
