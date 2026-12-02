import '../../../core/network/api_client.dart';
import '../domain/event.dart';
import '../domain/event_repository.dart';
import 'event_dto.dart';

class ApiEventRepository implements EventRepository {
  const ApiEventRepository(this._api);
  final ApiClient _api;

  @override
  Future<void> join(String eventId, String userId) async {
    await _api.request(
      '/events/$eventId/participants',
      method: 'POST',
      body: {'user_id': userId},
    );
  }

  @override
  Future<void> leave(String eventId, String userId) async {
    await _api.request(
      '/events/$eventId/participants/$userId',
      method: 'DELETE',
    );
  }

  @override
  Future<List<EventTag>> tags() async {
    final catalog = await _api.request('/tags') as List;
    return [
      for (final category in catalog.cast<Json>())
        ...decodeList(
          category['tags'],
          (tag) => (id: tag['id'] as String, label: tag['name'] as String),
        ),
    ];
  }

  @override
  Future<EventPage> discover({
    String? viewerId,
    String? cursor,
    EventQuery query = defaultEventQuery,
    bool includeMap = false,
    MapViewport? viewport,
    String? selectionToken,
    ({double latitude, double longitude})? origin,
  }) async {
    final result = await _api.request(
      '/events/discovery',
      method: 'POST',
      body: {
        'filters': {
          'viewer_id': viewerId,
          'q': query.text,
          'tag_id': query.tagId,
          'date_from': query.dateFrom,
          'date_to': query.dateTo,
          'free_only': query.freeOnly,
          'available_only': query.availableOnly,
        },
        'cursor': cursor,
        'sort': query.sort,
        'include_map': includeMap,
        'selection_token': selectionToken,
        'limit': 20,
        if (origin != null)
          'origin': {
            'latitude': origin.latitude,
            'longitude': origin.longitude,
          },
        if (viewport != null)
          'viewport': {
            'west': viewport.west,
            'south': viewport.south,
            'east': viewport.east,
            'north': viewport.north,
            'zoom': viewport.zoom,
            'center': {
              'latitude': viewport.latitude,
              'longitude': viewport.longitude,
            },
          },
      },
    ) as Json;
    final feed = result['feed'] as Json;
    final map = result['map'] as Json?;
    return (
      events: decodeList(feed['items'], decodeEvent),
      nextCursor: feed['next_cursor'] as String?,
      markers: decodeList(
        map?['items'] ?? const [],
        (item) => (
          id: item['id'] as String,
          eventId: item['event_id'] as String?,
          title: item['title'] as String?,
          latitude: (item['latitude'] as num).toDouble(),
          longitude: (item['longitude'] as num).toDouble(),
          count: item['count'] as int,
          selectionToken: item['selection_token'] as String?,
          bounds: _decodeBounds(item['bounds'] as Json?),
        ),
      ),
    );
  }

  @override
  Future<Event> get(String id, {String? viewerId}) async => decodeEvent(
    await _api.request(
      '/events/${Uri.encodeComponent(id)}',
      query: {'viewer_id': viewerId},
    ) as Json,
  );
}

EventMapBounds? _decodeBounds(Json? bounds) {
  if (bounds == null) return null;
  return (
    west: (bounds['west'] as num).toDouble(),
    south: (bounds['south'] as num).toDouble(),
    east: (bounds['east'] as num).toDouble(),
    north: (bounds['north'] as num).toDouble(),
  );
}
