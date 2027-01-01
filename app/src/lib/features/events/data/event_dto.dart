import '../../../core/network/api_client.dart';
import '../../profile/data/api_profile_repository.dart';
import '../domain/event.dart';
import '../domain/participation.dart';
import '../domain/participation_type.dart';
import 'event_tag_dto.dart';

class EventDto {
  const EventDto(this.json);
  final Json json;

  Event toDomain() {
    final place = json['location'] as Json?;
    final personal = json['personal_state'] as Json?;
    final organizer = json['organizer'] as Json?;
    return Event(
      id: json['id'] as String,
      occurrenceId: json['occurrence_id'] as String,
      title: json['title'] as String,
      description: json['description'] as String,
      startsAt: DateTime.parse(json['starts_at'] as String),
      endsAt: DateTime.tryParse(json['ends_at'] as String? ?? ''),
      timezone: json['timezone'] as String,
      allDay: json['is_all_day'] as bool,
      format: json['format'] as String,
      place: place == null ? null : decodeEventPlace(place),
      tags: List.unmodifiable(decodeList(json['tags'], decodeEventTag)),
      coverUrl: json['cover_url'] as String?,
      coverMediaId: json['cover_media_id'] as String?,
      status: json['status'] as String,
      participationType: ParticipationType.fromId(
        json['participation_type'] as String,
      ),
      organizer: organizer == null ? null : decodeProfile(organizer),
      coOrganizers: decodeList(
        json['co_organizers'] ?? const [],
        decodeProfile,
      ),
      isFavorite: personal?['is_favorite'] as bool? ?? false,
      participationStatus: ParticipationStatus.fromId(
        personal?['participation_status'],
      ),
      invitationId: personal?['invitation_id'] as String?,
      availableActions: {
        for (final action in ParticipationAction.values)
          if ((personal?['available_actions'] as List?)?.contains(action.id) ==
              true)
            action,
      },
      participantsCount: json['participants_count'] as int,
      onlineUrl: json['online_url'] as String?,
      priceType: json['price_type'] as String,
      price: json['price'] as String,
      capacity: json['capacity'] as int?,
    );
  }
}

Event decodeEvent(Json json) => EventDto(json).toDomain();

EventPlace decodeEventPlace(Json place) => EventPlace(
  name: place['name'] as String?,
  address: place['address_line'] as String?,
  city: place['city'] as String?,
  country: place['country'] as String?,
  latitude: double.tryParse(place['latitude'].toString()),
  longitude: double.tryParse(place['longitude'].toString()),
);
