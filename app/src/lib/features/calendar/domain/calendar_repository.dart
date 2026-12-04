import '../../events/domain/event.dart';

abstract interface class CalendarRepository {
  Future<List<Event>> list(String userId);
}
