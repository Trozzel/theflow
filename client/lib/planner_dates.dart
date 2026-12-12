import 'package:material_ui/material_ui.dart';

String calendarDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${twoDigits(date.month)}-${twoDigits(date.day)}';

String twoDigits(int value) => value.toString().padLeft(2, '0');

String formatPlannerDate(BuildContext context, String value) {
  final dateOnly = value.length == 10;
  // The bridge already expresses dates in the app's display time zone. Use UTC
  // only to preserve those wall-clock fields when creating a Dart DateTime.
  final date = DateTime.tryParse(dateOnly ? '${value}T00:00Z' : '${value}Z');
  if (date == null) return value;
  final day = MaterialLocalizations.of(context).formatCompactDate(date);
  if (dateOnly) return day;
  return '$day ${TimeOfDay.fromDateTime(date).format(context)}';
}
