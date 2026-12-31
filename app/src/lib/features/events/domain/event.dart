import '../../profile/domain/profile.dart';
import 'participation_type.dart';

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
    required this.participationType,
    required this.organizer,
    this.coOrganizers = const [],
    required this.isFavorite,
    required this.participationStatus,
    required this.participantsCount,
    required this.onlineUrl,
    required this.priceType,
    required this.price,
    required this.capacity,
  });

  final String id, occurrenceId, title, description, timezone;
  final DateTime startsAt;
  final DateTime? endsAt;
  final bool allDay, isFavorite;
  final String format, status;
  final ParticipationType participationType;
  final EventPlace? place;
  final List<EventTag> tags;
  final String? coverUrl, coverMediaId, participationStatus;
  final Profile? organizer;
  final List<Profile> coOrganizers;
  String? get organizerId => organizer?.id;
  Iterable<Profile> get organizers => [?organizer, ...coOrganizers];
  bool isOrganizer(String? id) =>
      id != null && organizers.any((person) => person.id == id);
  final String? onlineUrl;
  final String priceType, price;
  final int participantsCount;
  final int? capacity;
}

typedef EventCategory = ({String id, String label, String color});
typedef EventTag = ({String id, String label, EventCategory? category});
typedef EventTagGroup = ({EventCategory? category, List<EventTag> tags});

List<EventTagGroup> groupEventTags(List<EventTag> tags) {
  final groups = <String?, EventTagGroup>{};
  for (final tag in tags) {
    final category = tag.category;
    final group = groups.putIfAbsent(
      category?.id,
      () => (category: category, tags: <EventTag>[]),
    );
    group.tags.add(tag);
  }
  return groups.values.toList(growable: false);
}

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
      if (city case final locality?
          when !(address
                  ?.split(',')
                  .any((part) => part.trim() == locality.trim()) ??
              false))
        locality,
    ].whereType<String>().where((text) => text.trim().isNotEmpty),
  }.join(', ');
}
