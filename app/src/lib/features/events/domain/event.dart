class Event {
  const Event({
    required this.id,
    required this.occurrenceId,
    required this.title,
    required this.description,
    required this.startsAt,
    required this.endsAt,
    required this.timezone,
    required this.allDay,
    required this.format,
    required this.place,
    required this.tags,
    required this.coverUrl,
    required this.coverMediaId,
    required this.status,
    required this.visibility,
    required this.joinPolicy,
    required this.organizerId,
    required this.isFavorite,
    required this.participationStatus,
    required this.participantsCount,
    required this.onlineUrl,
    required this.registrationUrl,
    required this.priceMin,
    required this.priceMax,
    required this.currency,
    required this.capacity,
  });

  final String id, occurrenceId, title, description, timezone;
  final DateTime startsAt;
  final DateTime? endsAt;
  final bool allDay, isFavorite;
  final String format, status, visibility, joinPolicy;
  final EventPlace? place;
  final List<EventTag> tags;
  final String? coverUrl, coverMediaId, organizerId, participationStatus;
  final String? onlineUrl, registrationUrl, priceMin, priceMax, currency;
  final int participantsCount;
  final int? capacity;
}

typedef EventTag = ({String id, String label});

class EventPlace {
  const EventPlace({
    this.name,
    this.city,
    this.address,
    this.latitude,
    this.longitude,
  });
  final String? name, city, address;
  final double? latitude, longitude;

  String get label => {
    ...[
      name,
      address,
      city,
    ].whereType<String>().where((text) => text.trim().isNotEmpty),
  }.join(', ');
}
