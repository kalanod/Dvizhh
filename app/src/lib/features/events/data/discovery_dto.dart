import '../../../core/network/api_client.dart';
import '../domain/event_repository.dart';

Json encodeDiscoveryFilters(EventQuery query, {String? viewerId}) => {
  'viewer_id': viewerId,
  'q': query.text,
  'tag_id': query.tagId,
  'date_from': query.dateFrom,
  'date_to': query.dateTo,
  'free_only': query.freeOnly,
  'available_only': query.availableOnly,
};

Json encodeMapViewport(MapViewport viewport) => {
  'west': viewport.west,
  'south': viewport.south,
  'east': viewport.east,
  'north': viewport.north,
  'zoom': viewport.zoom,
  'center': {'latitude': viewport.latitude, 'longitude': viewport.longitude},
};
