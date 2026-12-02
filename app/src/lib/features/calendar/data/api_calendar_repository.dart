import '../../../core/network/api_client.dart';
import '../../events/data/event_dto.dart';
import '../../events/domain/event.dart';
import '../domain/calendar_repository.dart';

class ApiCalendarRepository implements CalendarRepository {
  const ApiCalendarRepository(this._api);
  final ApiClient _api;

  @override
  Future<List<Event>> list(String userId) async =>
      decodeList(await _api.request('/users/$userId/calendar'), decodeEvent);
}
