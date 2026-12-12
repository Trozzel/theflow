import 'package:material_ui/material_ui.dart';

import 'forecast_calendar.dart';
import 'inbox_store.dart';
import 'planner_dates.dart';

/// The task rows come from SQLite. Calendar events stay in the agenda's memory.
class ForecastAgenda extends StatefulWidget {
  const ForecastAgenda({
    super.key,
    required this.tasks,
    required this.taskRow,
    required this.calendarRevision,
  });

  final List<InboxTask> tasks;
  final Widget Function(InboxTask task) taskRow;
  final int calendarRevision;

  @override
  State<ForecastAgenda> createState() => _ForecastAgendaState();
}

class _ForecastAgendaState extends State<ForecastAgenda> {
  static const _pageDays = 30;
  static const _daysKey = ValueKey('forecast-calendar-days');
  int _loadedDays = _pageDays, _request = 0;
  DateTime? _through;
  List<ForecastEvent> _events = [];
  bool _loadingLater = false, _calendarError = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_request != 0) return;
    _loadedDays =
        PageStorage.maybeOf(context)?.readState(context, identifier: _daysKey)
            as int? ??
        _pageDays;
    _loadCalendar();
  }

  @override
  void didUpdateWidget(ForecastAgenda oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.calendarRevision != widget.calendarRevision ||
        (!_loadingLater && oldWidget.tasks != widget.tasks)) {
      _loadCalendar();
    }
  }

  Future<void> _loadCalendar({bool extend = false}) async {
    if (!mounted || !ForecastCalendar.supported || (extend && _loadingLater)) {
      return;
    }
    final request = ++_request;
    if (extend) setState(() => _loadingLater = true);
    final days = _loadedDays + (extend ? _pageDays : 0);
    final today = DateUtils.dateOnly(DateTime.now());
    final through = DateTime(today.year, today.month, today.day + days);
    try {
      final events = await ForecastCalendar.events(today, through);
      if (!mounted || request != _request) return;
      setState(() {
        _loadedDays = events == null ? _pageDays : days;
        _through = events == null ? null : through;
        _events = events ?? [];
        _loadingLater = false;
        _calendarError = false;
      });
      PageStorage.maybeOf(
        context,
      )?.writeState(context, _loadedDays, identifier: _daysKey);
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _loadingLater = false;
        _calendarError = true;
      });
    }
  }

  String _dayKey(DateTime day, DateTime today) =>
      day == today ? 'Today' : calendarDate(day);

  String _eventTime(ForecastEvent event, DateTime date) {
    if (event.allDay) return 'All day';
    final tomorrow = DateTime(date.year, date.month, date.day + 1);
    final startsToday = !event.start.isBefore(date);
    final endsToday = !event.end.isAfter(tomorrow);
    final start = TimeOfDay.fromDateTime(event.start).format(context);
    final end = TimeOfDay.fromDateTime(event.end).format(context);
    if (startsToday && endsToday) return '$start–$end';
    if (startsToday) return 'From $start';
    if (endsToday) return 'Until $end';
    return 'Continues';
  }

  Widget _eventRow(ForecastEvent event, DateTime day) {
    final theme = Theme.of(context);
    return ListTile(
      dense: true,
      leading: Icon(
        Icons.event_outlined,
        color: event.color == null
            ? theme.colorScheme.primary
            : Color(event.color!),
        size: 20,
      ),
      title: Text(event.title),
      subtitle: Text('${event.calendar} · ${_eventTime(event, day)}'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    final through = _through;
    final endKey = through == null ? null : calendarDate(through);
    final taskDays = <String, List<InboxTask>>{};
    for (final task in widget.tasks) {
      final key = task.forecastGroup;
      if (key == null) continue;
      if (endKey != null &&
          key != 'Overdue' &&
          key != 'Today' &&
          key.compareTo(endKey) >= 0) {
        continue;
      }
      (taskDays[key] ??= []).add(task);
    }
    final eventDays = <String, List<ForecastEvent>>{};
    for (final event in _events) {
      final start = event.start.isBefore(today)
          ? today
          : DateUtils.dateOnly(event.start);
      for (
        var day = start;
        (through == null || day.isBefore(through)) &&
            (day.isBefore(event.end) ||
                day == start && event.start == event.end);
        day = DateTime(day.year, day.month, day.day + 1)
      ) {
        (eventDays[_dayKey(day, today)] ??= []).add(event);
      }
    }
    final days = {...taskDays.keys, ...eventDays.keys}.toList()
      ..sort((a, b) {
        String order(String day) => switch (day) {
          'Overdue' => '',
          'Today' => calendarDate(today),
          _ => day,
        };
        return order(a).compareTo(order(b));
      });
    final theme = Theme.of(context);
    final indices = {for (final (index, day) in days.indexed) day: index};
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (event) {
        if (through != null &&
            !_calendarError &&
            (event.scrollDelta ?? 0) > 0 &&
            event.metrics.extentAfter < 220) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _loadCalendar(extend: true),
          );
        }
        return false;
      },
      child: ListView.builder(
        key: const PageStorageKey('forecast-agenda'),
        itemCount: days.length + 1,
        findChildIndexCallback: (key) =>
            key is ValueKey<String> ? indices[key.value] : null,
        itemBuilder: (context, index) {
          if (index == days.length) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (days.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text('Nothing scheduled'),
                  ),
                if (_calendarError)
                  TextButton(
                    onPressed: _loadCalendar,
                    child: const Text('Retry calendar events'),
                  )
                else if (through != null)
                  TextButton(
                    onPressed: _loadingLater
                        ? null
                        : () => _loadCalendar(extend: true),
                    child: Text(
                      _loadingLater ? 'Loading dates…' : 'Load later dates',
                    ),
                  ),
              ],
            );
          }
          final key = days[index];
          final events = eventDays[key] ?? [];
          final date = key == 'Today' ? today : DateTime.tryParse(key);
          final heading = date == null || key == 'Today'
              ? key
              : MaterialLocalizations.of(context).formatMediumDate(date);
          return Column(
            key: ValueKey(key),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (index > 0) const Divider(height: 25),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(heading, style: theme.textTheme.titleMedium),
              ),
              for (final task in taskDays[key] ?? const [])
                widget.taskRow(task),
              if (events.isNotEmpty && date != null) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                  child: Text(
                    'Calendar events',
                    style: theme.textTheme.labelMedium,
                  ),
                ),
                for (final event in events) _eventRow(event, date),
              ],
            ],
          );
        },
      ),
    );
  }
}
