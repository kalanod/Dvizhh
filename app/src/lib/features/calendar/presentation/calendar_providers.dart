import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_providers.dart';
import '../../events/presentation/event_time.dart';
import '../data/api_calendar_repository.dart';
import '../domain/calendar_repository.dart';
import '../domain/calendar_schedule.dart';

final calendarRepositoryProvider = Provider<CalendarRepository>((ref) {
  return ApiCalendarRepository(ref.watch(apiClientProvider));
});

final calendarProvider = FutureProvider.autoDispose.family((
  ref,
  String userId,
) {
  return ref.watch(calendarRepositoryProvider).list(userId);
});

final calendarScheduleProvider = Provider.autoDispose.family((
  ref,
  String userId,
) {
  return ref
      .watch(calendarProvider(userId))
      .whenData(
        (events) => CalendarSchedule(
          events.map(
            (event) => CalendarEntry(
              event,
              eventLocalTime(event.startsAt, event.timezone),
              event.endsAt == null
                  ? null
                  : eventLocalTime(event.endsAt!, event.timezone),
            ),
          ),
        ),
      );
});
