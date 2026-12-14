import 'package:material_ui/material_ui.dart';

import 'forecast_calendar.dart';
import 'documents.dart';
import 'inbox_store.dart';
import 'reminders.dart';

const settingsLocales = {
  'en-US': 'English (United States)',
  'en-GB': 'English (United Kingdom)',
  'en-AU': 'English (Australia)',
  'en-CA': 'English (Canada)',
  'fr-FR': 'Français (France)',
  'de-DE': 'Deutsch (Deutschland)',
  'es-ES': 'Español (España)',
  'it-IT': 'Italiano (Italia)',
  'ja-JP': '日本語 (日本)',
  'ko-KR': '한국어 (대한민국)',
  'pt-BR': 'Português (Brasil)',
  'zh-CN': '简体中文 (中国)',
};

Locale settingsLocale(String tag) {
  final parts = tag.split('-');
  return Locale(parts[0], parts[1]);
}

class AppTextScaler extends TextScaler {
  const AppTextScaler(this.system, this.percent);

  final TextScaler system;
  final int percent;

  @override
  double scale(double fontSize) => system.scale(fontSize * percent / 100);

  @override
  double get textScaleFactor => scale(14) / 14;

  @override
  bool operator ==(Object other) =>
      other is AppTextScaler &&
      system == other.system &&
      percent == other.percent;

  @override
  int get hashCode => Object.hash(system, percent);
}

class SettingsDialog extends StatefulWidget {
  const SettingsDialog({
    super.key,
    required this.initial,
    required this.store,
    required this.openSync,
  });

  final AppPreferences initial;
  final InboxStore store;
  final VoidCallback openSync;

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  late String locale = settingsLocales.containsKey(widget.initial.locale)
      ? widget.initial.locale!
      : '';
  late int textSize = widget.initial.textSize;
  late bool enterCreatesNext = widget.initial.enterCreatesNext;
  late TimeOfDay due = timeOfDay(widget.initial.dueMinutes);
  late TimeOfDay deferred = timeOfDay(widget.initial.deferredMinutes);
  bool saving = false;
  String? error;
  CalendarSettings? calendar;
  Set<String> selectedCalendars = {};
  bool calendarsChanged = false, loadingCalendars = false;
  String? calendarError;

  @override
  void initState() {
    super.initState();
    loadNotifications();
    if (ForecastCalendar.supported) loadCalendars();
  }

  ReminderSettings? notifications;
  bool remindersChanged = false;
  String? notificationError;

  Future<void> loadNotifications() async {
    try {
      final settings = await ReminderSettings.load();
      if (mounted) setState(() => notifications = settings);
    } catch (_) {
      if (mounted)
        setState(
          () => notificationError = 'Could not load notification settings.',
        );
    }
  }

  Widget notificationSettings(ReminderSettings options) {
    Widget toggle(String label, bool value, ValueChanged<bool> change) =>
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          value: value,
          onChanged: saving
              ? null
              : (next) => setState(() {
                  change(next);
                  remindersChanged = true;
                }),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Notifications', style: Theme.of(context).textTheme.titleMedium),
        const Text('For tasks and projects on this device.'),
        if (options.denied)
          Text(
            'Allow TheFlow in system notification settings to receive alerts.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        toggle('At due time', options.due, (value) => options.due = value),
        DropdownButtonFormField<int>(
          initialValue: options.minutes,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Before due time',
            border: OutlineInputBorder(),
          ),
          items: [
            for (final entry in const {
              0: 'Off',
              5: '5 minutes',
              10: '10 minutes',
              15: '15 minutes',
              30: '30 minutes',
              60: '1 hour',
              120: '2 hours',
              1440: '1 day',
            }.entries)
              DropdownMenuItem(value: entry.key, child: Text(entry.value)),
          ],
          onChanged: saving
              ? null
              : (value) => setState(() {
                  options.minutes = value!;
                  remindersChanged = true;
                }),
        ),
        toggle(
          'At deferred time',
          options.deferred,
          (value) => options.deferred = value,
        ),
        toggle(
          'Notification sound',
          options.sound,
          (value) => options.sound = value,
        ),
      ],
    );
  }

  Future<void> loadCalendars({bool connect = false}) async {
    setState(() {
      loadingCalendars = true;
      calendarError = null;
    });
    try {
      final value = await ForecastCalendar.settings(requestAccess: connect);
      if (!mounted) return;
      setState(() {
        calendar = value;
        selectedCalendars = {...?value?.selected};
        loadingCalendars = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        loadingCalendars = false;
        calendarError = 'Could not load calendars.';
      });
    }
  }

  TimeOfDay timeOfDay(int minutes) =>
      TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);

  Future<void> save() async {
    final value = AppPreferences(
      locale: locale.isEmpty ? null : locale,
      dueMinutes: due.hour * 60 + due.minute,
      deferredMinutes: deferred.hour * 60 + deferred.minute,
      textSize: textSize,
      enterCreatesNext: enterCreatesNext,
    );
    setState(() {
      saving = true;
      error = null;
    });
    try {
      if (remindersChanged && !await notifications!.save()) {
        notifications!.denied = true;
        throw StateError(
          'Allow notifications for TheFlow in system settings or turn off the alerts.',
        );
      }
      await widget.store.setPreferences(value);
      if (calendarsChanged) await ForecastCalendar.select(selectedCalendars);
      if (mounted) Navigator.pop(context, value);
    } catch (failure) {
      if (mounted) {
        setState(() {
          saving = false;
          error = failure is StateError ? failure.message : failure.toString();
        });
      }
    }
  }

  Widget timeSetting(
    String label,
    TimeOfDay time,
    ValueChanged<TimeOfDay> update,
  ) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    trailing: OutlinedButton.icon(
      icon: const Icon(Icons.schedule),
      label: Text(time.format(context)),
      onPressed: saving
          ? null
          : () async {
              final selected = await showTimePicker(
                context: context,
                initialTime: time,
                initialEntryMode: TimePickerEntryMode.input,
                helpText: label,
              );
              if (mounted && selected != null) setState(() => update(selected));
            },
    ),
  );

  Widget calendarSettings(BuildContext context) {
    final settings = calendar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Calendars', style: Theme.of(context).textTheme.titleMedium),
        if (calendarError case final message?)
          TextButton(onPressed: loadCalendars, child: Text('$message Retry'))
        else if (loadingCalendars)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: LinearProgressIndicator(),
          )
        else if (settings?.access == 'requestable')
          OutlinedButton.icon(
            icon: const Icon(Icons.event_outlined),
            label: const Text('Connect Calendar'),
            onPressed: saving ? null : () => loadCalendars(connect: true),
          )
        else if (settings?.access == 'denied')
          const Text(
            'Allow TheFlow in System Settings → Privacy & Security → Calendars.',
          )
        else if (settings != null) ...[
          Text(
            settings.calendars.isEmpty
                ? 'No calendars are available.'
                : 'Choose which calendars to show in Forecast.',
          ),
          for (final source in settings.calendars)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(source.name),
              subtitle: source.account.isEmpty ? null : Text(source.account),
              value: selectedCalendars.contains(source.id),
              onChanged: saving
                  ? null
                  : (selected) => setState(() {
                      calendarsChanged = true;
                      if (selected == true) {
                        selectedCalendars.add(source.id);
                      } else {
                        selectedCalendars.remove(source.id);
                      }
                    }),
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: const Text('Settings'),
      scrollable: true,
      content: SizedBox(
        width: 390,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: locale,
              decoration: const InputDecoration(
                labelText: 'Locale',
                helperText: 'Controls how dates and times are displayed.',
                helperMaxLines: 2,
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem(value: '', child: Text('System')),
                for (final entry in settingsLocales.entries)
                  DropdownMenuItem(
                    value: entry.key,
                    child: Text(entry.value, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: saving
                  ? null
                  : (value) => setState(() => locale = value!),
            ),
            DropdownButtonFormField<int>(
              isExpanded: true,
              initialValue: textSize,
              decoration: const InputDecoration(
                labelText: 'Text size',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final (size, label) in [
                  (90, 'Small'),
                  (100, 'Standard'),
                  (115, 'Large'),
                  (130, 'Extra large'),
                ])
                  DropdownMenuItem(value: size, child: Text('$label ($size%)')),
              ],
              onChanged: saving
                  ? null
                  : (value) => setState(() => textSize = value!),
            ),
            const Divider(height: 1),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                timeSetting('Default due time', due, (value) => due = value),
                timeSetting(
                  'Default deferred time',
                  deferred,
                  (value) => deferred = value,
                ),
                Text(
                  'Used when you enter a date without a time.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Enter creates the next task'),
              subtitle: const Text(
                'Keep the task entry field focused after adding a task.',
              ),
              value: enterCreatesNext,
              onChanged: saving
                  ? null
                  : (value) => setState(() => enterCreatesNext = value),
            ),
            if (notifications case final options?) ...[
              const Divider(height: 1),
              notificationSettings(options),
            ],
            if (notificationError case final message?) Text(message),
            if (calendar != null ||
                loadingCalendars ||
                calendarError != null) ...[
              const Divider(height: 1),
              calendarSettings(context),
            ],
            OutlinedButton.icon(
              onPressed: saving ? null : widget.openSync,
              icon: const Icon(Icons.sync),
              label: const Text('Sync'),
            ),
            if (documentsSupported)
              OutlinedButton.icon(
                onPressed: saving
                    ? null
                    : () => showDocuments(context, widget.store),
                icon: const Icon(Icons.attach_file),
                label: const Text('Local documents'),
              ),
            if (error case final message?)
              Text(
                message,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: saving ? null : save,
          child: const Text('Save'),
        ),
      ],
    ),
  );
}
