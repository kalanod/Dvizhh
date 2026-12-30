import '../../../core/network/api_client.dart';
import '../domain/event.dart';
import '../domain/event_repository.dart';
import '../domain/participation_type.dart';
import 'discovery_dto.dart';
import 'event_dto.dart';
import 'event_tag_dto.dart';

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
  Future<Map<ParticipationType, ParticipationOption>>
  participationTypes() async {
    final options = decodeList(
      await _api.request('/events/participation-types', authenticated: false),
      (data) => (
        type: ParticipationType.fromId(data['id'] as String),
        name: data['name'] as String,
        description: data['description'] as String,
      ),
    );
    final catalog = {
      for (final option in options)
        if (option.type.isAvailableInApp)
          option.type: (name: option.name, description: option.description),
    };
    if (ParticipationType.values.any(
      (type) => type.isAvailableInApp && !catalog.containsKey(type),
    )) {
      throw const FormatException('Не удалось загрузить типы участия.');
    }
    return Map.unmodifiable(catalog);
  }

  @override
  Future<List<EventTagGroup>> tagCatalog() async =>
      decodeList(await _api.request('/tags'), decodeEventTagGroup);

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
        'filters': encodeDiscoveryFilters(query, viewerId: viewerId),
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
        if (viewport != null) 'viewport': encodeMapViewport(viewport),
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
  Future<Event> get(String id, {String? viewerId}) async {
    final event = decodeEvent(
      await _api.request(
        '/events/${Uri.encodeComponent(id)}',
        query: {'viewer_id': viewerId},
      ) as Json,
    );
    if (!event.participationType.isAvailableInApp &&
        (viewerId == null || viewerId != event.organizerId)) {
      throw const ApiFailure('Запрашиваемые данные не найдены.', status: 404);
    }
    return event;
  }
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
