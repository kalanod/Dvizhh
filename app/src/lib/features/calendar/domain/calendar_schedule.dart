import '../../events/domain/event.dart';

// UTC here represents a civil date, not the instant the event starts.
// Calendar arithmetic then stays independent of device DST transitions.
DateTime calendarDay(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);

class CalendarEntry {
  CalendarEntry(this.event, this.start, this.end)
    : first = calendarDay(start),
      last = calendarDay(
        end != null && end.isAfter(start)
            ? end.subtract(const Duration(microseconds: 1))
            : start,
      );

  final Event event;
  final DateTime start, first, last;
  final DateTime? end;

  bool includes(DateTime day) => !day.isBefore(first) && !day.isAfter(last);
}

class CalendarSchedule {
  CalendarSchedule(Iterable<CalendarEntry> entries)
    : _entries = entries.toList()
        ..sort((a, b) {
          final day = a.first.compareTo(b.first);
          if (day != 0) return day;
          if (a.event.allDay != b.event.allDay) return a.event.allDay ? -1 : 1;
          final hour = a.start.hour.compareTo(b.start.hour);
          if (hour != 0) return hour;
          return a.start.minute.compareTo(b.start.minute);
        });

  final List<CalendarEntry> _entries;

  List<CalendarEntry> on(DateTime day) => [
    for (final entry in _entries)
      if (entry.includes(day)) entry,
  ];

  CalendarEntry? after(DateTime day) {
    for (final entry in _entries) {
      if (entry.first.isAfter(day)) return entry;
    }
    return null;
  }

  // Clip spans to the visible page, even for long-running events.
  Map<DateTime, List<CalendarEntry>> page(DateTime first, int days) {
    final limit = first.add(Duration(days: days));
    final result = <DateTime, List<CalendarEntry>>{};
    for (final entry in _entries) {
      if (!entry.first.isBefore(limit)) break;
      if (entry.last.isBefore(first)) continue;
      var day = entry.first.isBefore(first) ? first : entry.first;
      while (day.isBefore(limit) && !day.isAfter(entry.last)) {
        (result[day] ??= []).add(entry);
        day = day.add(const Duration(days: 1));
      }
    }
    return result;
  }
}
