import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../domain/event.dart';

final _zonesReady = (() {
  tz_data.initializeTimeZones();
  return true;
})();

tz.Location eventZone(String zone) {
  if (!_zonesReady) return tz.UTC;
  try {
    return tz.getLocation(zone);
  } on tz.LocationNotFoundException {
    return tz.UTC;
  }
}

tz.TZDateTime eventLocalTime(DateTime time, String zone) =>
    tz.TZDateTime.from(time, eventZone(zone));

String eventDateLabel(BuildContext context, Event event) {
  final localizations = MaterialLocalizations.of(context);
  final local = eventLocalTime(event.startsAt, event.timezone);
  final date = localizations.formatFullDate(local);
  if (event.allDay) return '$date · весь день';
  final time = localizations.formatTimeOfDay(
    TimeOfDay.fromDateTime(local),
    alwaysUse24HourFormat: true,
  );
  return '$date · $time';
}
