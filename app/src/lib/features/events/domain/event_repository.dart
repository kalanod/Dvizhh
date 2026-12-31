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

enum EventPeriod { current, past, all }

typedef OccurrenceTarget = ({
  String occurrenceId,
  double latitude,
  double longitude,
});
typedef DiscoveryScope = ({EventPeriod period, OccurrenceTarget? target});

typedef EventQuery = ({
  DiscoveryScope scope,
  String text,
  String? tagId,
  String? dateFrom,
  String? dateTo,
  bool availableOnly,
  String sort,
});

const defaultEventQuery = (
  scope: (period: EventPeriod.current, target: null),
  text: '',
  tagId: null,
  dateFrom: null,
  dateTo: null,
  availableOnly: false,
  sort: 'novelty',
);

EventQuery eventOccurrenceQuery(OccurrenceTarget target) => (
  scope: (period: EventPeriod.all, target: target),
  text: defaultEventQuery.text,
  tagId: defaultEventQuery.tagId,
  dateFrom: defaultEventQuery.dateFrom,
  dateTo: defaultEventQuery.dateTo,
  availableOnly: defaultEventQuery.availableOnly,
  sort: defaultEventQuery.sort,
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
