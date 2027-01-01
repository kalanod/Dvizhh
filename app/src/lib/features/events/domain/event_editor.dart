import '../../profile/domain/profile.dart';
import 'event.dart';
import 'participation.dart';
import 'participation_type.dart';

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
  String price,
  int? capacity,
  ParticipationType participationType,
});

typedef PlaceSuggestion = ({
  String title,
  String subtitle,
  String address,
  String uri,
});
typedef EventParticipant = ({
  Profile profile,
  ParticipationStatus status,
  Set<ParticipantAction> actions,
});

abstract interface class EventEditorRepository {
  Future<Event> createDraft(String actorId, EventInput input);
  Future<Event> update(String eventId, String actorId, EventInput input);
  Future<Event> publish(String eventId, String actorId);
  Future<Event> cancel(String eventId, String actorId);
  Future<Event> setCover(String eventId, String actorId, String? mediaId);
  Future<List<PlaceSuggestion>> suggest(String query);
  Future<EventPlace> resolvePlace(String query, {String uri = ''});
  Future<List<EventParticipant>> participants(String id);
  Future<void> manageParticipant(
    String id,
    String userId,
    String actorId,
    ParticipantAction action,
  );
}

extension EventEditorPlaceLookup on EventEditorRepository {
  Future<EventPlace> resolvePlaceAt({
    required double latitude,
    required double longitude,
  }) async {
    final place = await resolvePlace('$longitude,$latitude');
    return EventPlace(
      name: place.name,
      city: place.city,
      country: place.country,
      address: place.address,
      latitude: latitude,
      longitude: longitude,
    );
  }
}
