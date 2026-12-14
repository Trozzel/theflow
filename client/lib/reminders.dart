import 'dart:async';
import 'package:flutter/services.dart';

import 'inbox_store.dart';

const _channel = MethodChannel('theflow/reminders');

class ReminderSettings {
  bool due, deferred, sound, denied;
  int minutes;

  ReminderSettings(Map data)
    : due = data['due'] == true,
      deferred = data['deferred'] == true,
      sound = data['sound'] != false,
      minutes = data['minutes'] as int? ?? 0,
      denied = data['denied'] == true;

  bool get enabled => due || deferred || minutes > 0;

  static Future<ReminderSettings?> load() async {
    try {
      final data = await _channel.invokeMapMethod<String, Object?>('settings');
      return data == null ? null : ReminderSettings(data);
    } on MissingPluginException {
      return null;
    }
  }

  Future<bool> save() async =>
      await _channel.invokeMethod<bool>('save', {
        'due': due,
        'deferred': deferred,
        'sound': sound,
        'minutes': minutes,
      }) ??
      false;
}

class ReminderScheduler {
  ReminderScheduler(this.onFailure);
  final void Function() onFailure;
  Timer? _refill;
  bool _busy = false, _again = false, _disposed = false;
  bool _reported = false;

  void dispose() {
    _disposed = true;
    _refill?.cancel();
  }

  // A save or sync can finish while Apple is still updating pending requests.
  // Always finish with a fresh database snapshot, never an older queue.
  Future<void> refresh(InboxStore store) async {
    if (_disposed) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        _refill?.cancel();
        final settings = await ReminderSettings.load();
        if (settings == null || _disposed) return;
        final alerts = settings.enabled && !settings.denied
            ? await store.upcomingReminders(
                settings.due,
                settings.minutes,
                settings.deferred,
              )
            : const <Map>[];
        if (_disposed || _again) continue;
        await _channel.invokeMethod<void>('replace', alerts);
        _reported = false;
        if (!_disposed && alerts.length == 60) {
          final first = DateTime.fromMillisecondsSinceEpoch(
            (alerts.first['fire'] as int) * 1000,
          );
          _refill = Timer(
            first.difference(DateTime.now()) + const Duration(seconds: 1),
            () => refresh(store),
          );
        }
      } while (_again && !_disposed);
    } catch (_) {
      if (!_disposed) {
        if (!_reported) onFailure();
        _reported = true;
        _refill = Timer(const Duration(minutes: 1), () => refresh(store));
      }
    } finally {
      _busy = false;
    }
  }
}
