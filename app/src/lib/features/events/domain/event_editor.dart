import 'event.dart';

typedef EventInput = ({
  String title,
  String description,
  List<String> tagIds,
  DateTime startsAt,
  DateTime? endsAt,
  String timezone,
  bool allDay,
  String format,
  EventPlace? place,
  String? onlineUrl,
  String? registrationUrl,
  String? priceMin,
  String? priceMax,
  String currency,
  int? capacity,
  String visibility,
  String joinPolicy,
});

typedef PlaceSuggestion = ({
  String title,
  String subtitle,
  String address,
  String uri,
});
typedef EventParticipant = ({String userId, String displayName, String status});

abstract interface class EventEditorRepository {
  Future<Event> createDraft(String actorId, EventInput input);
  Future<Event> update(String eventId, String actorId, EventInput input);
  Future<Event> publish(String eventId, String actorId);
  Future<Event> cancel(String eventId, String actorId);
  Future<Event> setCover(String eventId, String actorId, String? mediaId);
  Future<List<PlaceSuggestion>> suggest(String query);
  Future<EventPlace> resolvePlace(String query, {String uri = ''});
  Future<List<EventParticipant>> participants(String id);
  Future<void> review(String id, String userId, String actorId, bool accept);
}
