import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ForecastCalendar {
  static const _channel = MethodChannel('theflow/forecast_calendar');

  static bool get supported => defaultTargetPlatform == TargetPlatform.macOS;

  static Future<CalendarSettings?> settings({
    bool requestAccess = false,
  }) async {
    if (!supported) return null;
    try {
      final data = await _channel.invokeMapMethod<String, Object?>(
        requestAccess ? 'connect' : 'settings',
      );
      return data == null ? null : CalendarSettings.fromMap(data);
    } on MissingPluginException {
      return null;
    }
  }

  static Future<void> select(Set<String> ids) =>
      _channel.invokeMethod<void>('select', ids.toList());

  // A null result means Calendar integration is off or permission was revoked.
  static Future<List<ForecastEvent>?> events(
    DateTime start,
    DateTime end,
  ) async {
    if (!supported) return null;
    try {
      final rows = await _channel.invokeListMethod<Map>('events', {
        'start': start.millisecondsSinceEpoch,
        'end': end.millisecondsSinceEpoch,
      });
      return rows?.map(ForecastEvent.fromMap).toList();
    } on MissingPluginException {
      return null;
    }
  }
}

class CalendarSettings {
  CalendarSettings.fromMap(Map<String, Object?> data)
    : access = data['access'] as String,
      selected = (data['selected'] as List).cast<String>().toSet(),
      calendars = [
        for (final row in data['calendars'] as List)
          (
            id: row['id'] as String,
            name: row['name'] as String,
            account: row['account'] as String,
          ),
      ];

  final String access;
  final Set<String> selected;
  final List<({String id, String name, String account})> calendars;
}

class ForecastEvent {
  ForecastEvent.fromMap(Map row)
    : title = row['title'] as String,
      calendar = row['calendar'] as String,
      start = DateTime.fromMillisecondsSinceEpoch(row['start'] as int),
      end = DateTime.fromMillisecondsSinceEpoch(row['end'] as int),
      allDay = row['allDay'] as bool,
      color = row['color'] as int?;

  final String title, calendar;
  final DateTime start, end;
  final bool allDay;
  final int? color;
}
