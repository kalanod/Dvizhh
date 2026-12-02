import '../../../core/network/api_client.dart';
import '../domain/event.dart';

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
      tags: List.unmodifiable(
        decodeList(
          json['tags'],
          (tag) => (
            id: tag['id'] as String,
            label: (tag['label'] ?? tag['name']) as String,
          ),
        ),
      ),
      coverUrl: json['cover_url'] as String?,
      coverMediaId: json['cover_media_id'] as String?,
      status: json['status'] as String,
      visibility: json['visibility'] as String,
      joinPolicy: json['join_policy'] as String,
      organizerId: organizer?['id'] as String?,
      isFavorite: personal?['is_favorite'] as bool? ?? false,
      participationStatus: personal?['participation_status'] as String?,
      participantsCount: json['participants_count'] as int,
      onlineUrl: json['online_url'] as String?,
      registrationUrl: json['registration_url'] as String?,
      priceMin: json['price_min']?.toString(),
      priceMax: json['price_max']?.toString(),
      currency: json['currency'] as String?,
      capacity: json['capacity'] as int?,
    );
  }
}

Event decodeEvent(Json json) => EventDto(json).toDomain();

EventPlace decodeEventPlace(Json place) => EventPlace(
  name: place['name'] as String?,
  address: place['address_line'] as String?,
  city: place['city'] as String?,
  latitude: double.tryParse(place['latitude'].toString()),
  longitude: double.tryParse(place['longitude'].toString()),
);
