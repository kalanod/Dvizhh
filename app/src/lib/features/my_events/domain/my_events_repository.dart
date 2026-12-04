import '../../events/domain/event.dart';

enum PersonalEventList {
  favorites('Избранное'),
  participating('Участвую'),
  requested('Заявки'),
  organized('Организую'),
  drafts('Черновики');

  const PersonalEventList(this.label);
  final String label;
}

abstract interface class MyEventsRepository {
  Future<List<Event>> list(
    String userId,
    PersonalEventList list, {
    int offset = 0,
    int limit = 20,
  });
  Future<Event> setFavorite(String userId, String eventId, bool enabled);
  Future<Event> setDismissed(String userId, String eventId, bool enabled);
}
