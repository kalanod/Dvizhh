import 'event.dart';
import 'participation_type.dart';

typedef EventPage = ({
  List<Event> events,
  String? nextCursor,
  List<EventMarker> markers,
});
typedef EventMarker = ({
  String id,
  String? eventId,
  String? title,
  double latitude,
  double longitude,
  int count,
  String? selectionToken,
  EventMapBounds? bounds,
});
typedef EventMapBounds = ({
  double west,
  double south,
  double east,
  double north,
});
typedef EventQuery = ({
  String text,
  String? tagId,
  String? dateFrom,
  String? dateTo,
  bool freeOnly,
  bool availableOnly,
  String sort,
});

const defaultEventQuery = (
  text: '',
  tagId: null,
  dateFrom: null,
  dateTo: null,
  freeOnly: false,
  availableOnly: false,
  sort: 'novelty',
);

typedef MapViewport = ({
  double west,
  double south,
  double east,
  double north,
  double latitude,
  double longitude,
  double zoom,
});

abstract interface class EventRepository {
  Future<EventPage> discover({
    String? viewerId,
    String? cursor,
    EventQuery query = defaultEventQuery,
    bool includeMap = false,
    MapViewport? viewport,
    String? selectionToken,
    ({double latitude, double longitude})? origin,
  });

  Future<Event> get(String id, {String? viewerId});
  Future<List<EventTagGroup>> tagCatalog();
  Future<Map<ParticipationType, ParticipationOption>> participationTypes();
  Future<void> join(String eventId, String userId);
  Future<void> leave(String eventId, String userId);
}
