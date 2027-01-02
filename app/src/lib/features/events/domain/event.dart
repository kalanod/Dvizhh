import '../../profile/domain/profile.dart';
import 'participation_type.dart';
import 'participation.dart';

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
    this.availableActions = const {},
    this.invitationId,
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
  final String? coverUrl, coverMediaId, invitationId;
  final ParticipationStatus? participationStatus;
  final Set<ParticipationAction> availableActions;
  final Profile? organizer;
  final List<Profile> coOrganizers;
  String? get organizerId => organizer?.id;
  Iterable<Profile> get organizers => [?organizer, ...coOrganizers];
  bool isOrganizer(String? id) =>
      id != null && organizers.any((person) => person.id == id);
  bool canViewGallery(String? viewerId) =>
      viewerId != null &&
      (viewerId == organizerId ||
          participationStatus == ParticipationStatus.going ||
          participationStatus == ParticipationStatus.attended);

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
    this.country,
    this.address,
    this.latitude,
    this.longitude,
  });
  final String? name, city, country, address;
  final double? latitude, longitude;

  /// Full address for editing, copying and routing.
  String get label => labelFor(null);

  String labelFor(AddressLocality? viewer) {
    final parts = (address ?? '')
        .split(',')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    final locality = city?.trim() ?? '';
    final venue = name?.trim() ?? '';
    final cityKey = _cityKey(locality);
    final countryKey = _countryKey(viewer?.country);
    final sameCountry =
        countryKey.isNotEmpty &&
        (country == null || _countryKey(country) == countryKey);
    final countryIndex = sameCountry
        ? parts.indexWhere((part) => _countryKey(part) == countryKey)
        : -1;
    final viewerCity = _cityKey(viewer?.city);
    final cityIndex = parts.indexWhere((part) => _cityKey(part) == viewerCity);
    // Without structured country data, preserve a foreign prefix and its city.
    final hideCity =
        viewerCity.isNotEmpty &&
        (cityKey.isEmpty || cityKey == viewerCity) &&
        (country == null || sameCountry) &&
        (countryIndex >= 0 || cityIndex <= 0 || countryKey.isEmpty);
    final labels = <String>[];
    if (venue.isNotEmpty && _key(venue) != _key(address)) labels.add(venue);
    final hasCity = parts.any((part) => _cityKey(part) == cityKey);
    if (!hideCity &&
        !hasCity &&
        locality.isNotEmpty &&
        _cityKey(venue) != cityKey) {
      parts.insert(countryIndex == 0 ? 1 : 0, locality);
    }
    for (final part in parts) {
      if (sameCountry && _countryKey(part) == countryKey) continue;
      if (hideCity && _cityKey(part) == viewerCity) continue;
      if (_key(part) == _key(venue) && labels.isNotEmpty) continue;
      labels.add(part);
    }
    // A city-only event must still have a usable label.
    return labels.isNotEmpty
        ? labels.join(', ')
        : (locality.isNotEmpty ? locality : parts.join(', '));
  }
}

typedef AddressLocality = ({String? city, String? country});

String _key(String? text) => (text ?? '')
    .trim()
    .toLowerCase()
    .replaceAll('ё', 'е')
    .replaceAll(RegExp(r'\s+'), ' ');

String _cityKey(String? text) =>
    _key(text).replaceFirst(RegExp(r'^(?:г\. *|город )'), '');

String _countryKey(String? text) => switch (_key(text)) {
  'рф' || 'российская федерация' || 'russia' => 'россия',
  final value => value,
};
