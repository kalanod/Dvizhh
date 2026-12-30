import '../../../core/network/api_client.dart';
import '../../events/data/event_dto.dart';
import '../../events/domain/event.dart';
import '../domain/my_events_repository.dart';

class ApiMyEventsRepository implements MyEventsRepository {
  const ApiMyEventsRepository(this._api);
  final ApiClient _api;

  @override
  Future<List<Event>> list(
    String userId,
    PersonalEventList list, {
    int offset = 0,
    int limit = 20,
  }) async {
    final path = switch (list) {
      PersonalEventList.favorites => 'favorites',
      PersonalEventList.drafts => 'drafts',
      _ => 'events',
    };
    return decodeList(
      await _api.request(
        '/users/$userId/$path',
        query: {
          if (path == 'events') 'kind': list.name,
          'sort': 'start_desc',
          'offset': offset,
          'limit': limit,
        },
      ),
      decodeEvent,
    );
  }

  @override
  Future<Event> setFavorite(
    String userId,
    String eventId,
    bool enabled,
  ) async => decodeEvent(
    await _api.request(
      '/users/$userId/favorites/$eventId',
      method: enabled ? 'PUT' : 'DELETE',
    ) as Json,
  );

  @override
  Future<Event> setDismissed(
    String userId,
    String eventId,
    bool enabled,
  ) async => decodeEvent(
    await _api.request(
      '/users/$userId/dismissed/$eventId',
      method: enabled ? 'PUT' : 'DELETE',
    ) as Json,
  );
}
