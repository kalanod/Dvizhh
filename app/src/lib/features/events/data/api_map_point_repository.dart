import '../../../core/network/api_client.dart';
import '../domain/event_repository.dart';
import '../domain/map_points.dart';
import 'discovery_dto.dart';
import 'event_dto.dart';

class ApiMapPointRepository implements MapPointRepository {
  const ApiMapPointRepository(this._api);
  final ApiClient _api;

  @override
  Future<EventMapPointPage> points(
    MapPointQuery query,
    MapViewport area, {
    String? revision,
    String? cursor,
  }) async {
    final result = await _api.request(
      '/events/discovery/cell',
      method: 'POST',
      body: {
        'filters': encodeDiscoveryFilters(query.filters),
        'sort': query.filters.sort,
        'viewport': encodeMapViewport(area),
        'revision': ?revision,
        'cursor': ?cursor,
        if (query.origin case final origin?)
          'origin': {
            'latitude': origin.latitude,
            'longitude': origin.longitude,
          },
      },
    ) as Json;
    return (
      items: decodeList(result['items'], decodeMapPoint),
      revision: result['revision'] as String?,
      unchanged: result['unchanged'] as bool,
      nextCursor: result['next_cursor'] as String?,
    );
  }
}

EventMapPoint decodeMapPoint(Json item) => (
  event: decodeEvent(item['event'] as Json),
  isPast: item['is_past'] as bool? ?? false,
  latitude: (item['latitude'] as num).toDouble(),
  longitude: (item['longitude'] as num).toDouble(),
  borderColor: item['border_color'] as String?,
  shape: item['shape'] as String? ?? 'circle',
  rank: List<Object?>.of(item['rank'] as List),
);
