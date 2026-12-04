import '../../../core/network/api_client.dart';
import '../domain/event.dart';

EventCategory _decodeCategory(Json json) => (
  id: json['id'] as String,
  label: json['name'] as String,
  color: json['color'] as String,
);

EventTag decodeEventTag(Json json, {EventCategory? category}) => (
  id: json['id'] as String,
  label: (json['name'] ?? json['label']) as String,
  category:
      category ??
      (json['category'] is Json
          ? _decodeCategory(json['category'] as Json)
          : null),
);

EventTagGroup decodeEventTagGroup(Json json) {
  final category = _decodeCategory(json);
  return (
    category: category,
    tags: List.unmodifiable(
      (json['tags'] as List).cast<Json>().map(
        (tag) => decodeEventTag(tag, category: category),
      ),
    ),
  );
}
