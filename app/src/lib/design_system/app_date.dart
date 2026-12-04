import 'package:material_ui/material_ui.dart';

String appCompactDate(DateTime date, {DateTime? today}) {
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  final dayMonth = '$day.$month';
  return _isCurrentYear(date, today) ? dayMonth : '$dayMonth.${date.year}';
}

String appReadableDate(BuildContext context, DateTime date, {DateTime? today}) {
  final localizations = MaterialLocalizations.of(context);
  return _isCurrentYear(date, today)
      ? localizations.formatMediumDate(date)
      : localizations.formatFullDate(date);
}

bool _isCurrentYear(DateTime date, DateTime? today) =>
    date.year == (today ?? DateTime.now()).year;
