import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_store.dart';
import 'planner_dates.dart';

class RepeatDraft {
  RepeatDraft(this.task) {
    original = task.repeat?['settings'] as Map<String, dynamic>?;
    enabled = task.repeat != null;
    final settings = original;
    if (settings != null) {
      frequency = settings['frequency'];
      interval = '${settings['interval']}';
      mode = settings['mode'];
      basedOn = settings['based_on'];
      weekdays = Set<String>.from(settings['weekdays']);
      final end = settings['end'] as Map;
      endKind = end['kind'];
      endDate = end['date'];
      completions = '${end['completions'] ?? 1}';
      originalEncoding = jsonEncode(_settings);
    }
  }

  final RepeatOwner task;
  late final Map<String, dynamic>? original;
  String? originalEncoding;
  late bool enabled;
  String frequency = 'WEEKLY';
  String interval = '1';
  String mode = 'Regularly';
  String basedOn = 'Due';
  Set<String> weekdays = {};
  String endKind = 'never';
  String? endDate;
  String completions = '1';

  bool get custom => task.repeat != null && original == null;

  Map<String, Object?> get _settings {
    final step = int.tryParse(interval) ?? 0;
    return {
      'frequency': frequency,
      'interval': step > 65535 ? 0 : step,
      'mode': mode,
      'based_on': basedOn,
      'weekdays': [
        for (final day in _days.keys)
          if (weekdays.contains(day)) day,
      ],
      'end': {
        'kind': endKind,
        if (endKind == 'on_date') 'date': endDate ?? '',
        if (endKind == 'after') 'completions': int.tryParse(completions) ?? 0,
      },
    };
  }

  Map<String, Object?> get patch {
    if (!enabled) return {'kind': task.repeat == null ? 'keep' : 'remove'};
    final settings = _settings;
    if (custom || originalEncoding == jsonEncode(settings)) {
      return {'kind': 'keep'};
    }
    return {'kind': 'set', 'settings': settings};
  }

  String? get fieldError {
    if (patch['kind'] != 'set') return null;
    final step = int.tryParse(interval) ?? 0;
    if (step < 1 || step > 65535) return 'Enter an interval from 1 to 65535.';
    if (endKind == 'on_date' && endDate == null) return 'Choose an end date.';
    if (endKind == 'after' && (int.tryParse(completions) ?? 0) < 1) {
      return 'Enter at least 1 completion.';
    }
    return null;
  }
}

const _days = {
  'MO': 'Mon',
  'TU': 'Tue',
  'WE': 'Wed',
  'TH': 'Thu',
  'FR': 'Fri',
  'SA': 'Sat',
  'SU': 'Sun',
};

class RepeatEditor extends StatefulWidget {
  const RepeatEditor({
    super.key,
    required this.draft,
    required this.due,
    required this.deferred,
    required this.store,
    required this.dateDefaults,
    required this.enabled,
    required this.onChanged,
  });

  final RepeatDraft draft;
  final String due;
  final String deferred;
  final InboxStore store;
  final (int, int) dateDefaults;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  State<RepeatEditor> createState() => _RepeatEditorState();
}

class _RepeatEditorState extends State<RepeatEditor> {
  Timer? timer;
  String? previewKey;
  String? preview;
  Map<String, dynamic>? previewDates;
  bool previewError = false;

  @override
  void initState() {
    super.initState();
    refreshPreview();
  }

  @override
  void didUpdateWidget(RepeatEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    refreshPreview();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void refreshPreview() {
    final draft = widget.draft;
    final patch = draft.patch;
    final key = jsonEncode([
      widget.due,
      widget.deferred,
      patch,
      widget.dateDefaults.$1,
      widget.dateDefaults.$2,
    ]);
    if (previewKey == key) return;
    previewKey = key;
    timer?.cancel();
    previewError = false;
    preview = draft.fieldError;
    previewDates = null;
    if (!draft.enabled || preview != null) return;
    final due = widget.due;
    final deferred = widget.deferred;
    timer = Timer(const Duration(milliseconds: 250), () async {
      try {
        final next = await widget.store.preview(
          draft.task,
          due,
          deferred,
          patch,
        );
        if (!mounted || previewKey != key) return;
        setState(() {
          preview = next == null ? 'No further occurrence' : null;
          previewDates = next;
        });
      } catch (error) {
        if (!mounted || previewKey != key) return;
        setState(() {
          preview = error is StateError ? error.message : error.toString();
          previewError = true;
        });
      }
    });
  }

  Widget choices(
    String label,
    String current,
    Map<String, String> options,
    ValueChanged<String> change,
  ) => InputDecorator(
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: current,
        isExpanded: true,
        isDense: true,
        items: [
          for (final option in options.entries)
            DropdownMenuItem(value: option.key, child: Text(option.value)),
        ],
        onChanged: widget.enabled
            ? (value) {
                if (value != null) {
                  change(value);
                  widget.onChanged();
                }
              }
            : null,
      ),
    ),
  );

  Widget positiveNumber(
    String label,
    String value,
    ValueChanged<String> change,
  ) => TextFormField(
    initialValue: value,
    readOnly: !widget.enabled,
    keyboardType: TextInputType.number,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
    onChanged: (value) {
      change(value);
      widget.onChanged();
    },
  );

  Future<void> selectEndDate() async {
    final draft = widget.draft;
    final date = await showDatePicker(
      context: context,
      initialDate:
          DateTime.tryParse(draft.endDate ?? '') ??
          DateTime.tryParse(
            (draft.basedOn == 'Due' ? widget.due : widget.deferred)
                .split(' ')
                .first,
          ) ??
          DateTime.now(),
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
    );
    if (!mounted || date == null) return;
    draft.endDate = calendarDate(date);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    if (!draft.enabled) {
      return Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.repeat),
          label: Text(
            draft.task.repeat == null ? 'Add repetition' : 'Keep repetition',
          ),
          onPressed: widget.enabled
              ? () {
                  draft.enabled = true;
                  if (draft.task.repeat == null) {
                    draft.basedOn =
                        widget.due.isEmpty && widget.deferred.isNotEmpty
                        ? 'Deferred'
                        : 'Due';
                  }
                  widget.onChanged();
                }
              : null,
        ),
      );
    }

    final theme = Theme.of(context);
    final zone = draft.task.repeat?['zone'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text(
          draft.custom ? 'Custom repeat' : 'Repeat',
          style: theme.textTheme.titleMedium,
        ),
        if (zone != null && zone != draft.task.timezone)
          Text('Repeats in $zone'),
        if (!draft.custom) ...[
          Row(
            spacing: 10,
            children: [
              SizedBox(
                width: 82,
                child: positiveNumber(
                  'Every',
                  draft.interval,
                  (value) => draft.interval = value,
                ),
              ),
              Expanded(
                child: choices(
                  'Frequency',
                  draft.frequency,
                  const {'DAILY': 'Day', 'WEEKLY': 'Week', 'MONTHLY': 'Month'},
                  (value) {
                    draft.frequency = value;
                    if (value != 'WEEKLY') draft.weekdays.clear();
                  },
                ),
              ),
            ],
          ),
          choices('Schedule', draft.mode, const {
            'Regularly': 'Regularly',
            'FromCompletion': 'From Completion',
          }, (value) => draft.mode = value),
          choices('Based on', draft.basedOn, const {
            'Due': 'Due',
            'Deferred': 'Deferred',
          }, (value) => draft.basedOn = value),
          if (draft.frequency == 'WEEKLY') ...[
            const Text('Only on'),
            Wrap(
              spacing: 5,
              runSpacing: 4,
              children: [
                for (final day in _days.entries)
                  FilterChip(
                    label: Text(day.value),
                    selected: draft.weekdays.contains(day.key),
                    onSelected: widget.enabled
                        ? (selected) {
                            if (selected) {
                              draft.weekdays.add(day.key);
                            } else {
                              draft.weekdays.remove(day.key);
                            }
                            widget.onChanged();
                          }
                        : null,
                  ),
              ],
            ),
          ],
          choices('End', draft.endKind, const {
            'never': 'Never',
            'on_date': 'On Date',
            'after': 'After Completions',
          }, (value) => draft.endKind = value),
          if (draft.endKind == 'on_date')
            OutlinedButton.icon(
              onPressed: widget.enabled ? selectEndDate : null,
              icon: const Icon(Icons.calendar_today),
              label: Text(switch (draft.endDate) {
                final date? => formatPlannerDate(context, date),
                null => 'Choose end date',
              }),
            ),
          if (draft.endKind == 'after')
            positiveNumber(
              'Completions remaining',
              draft.completions,
              (value) => draft.completions = value,
            ),
        ],
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: theme.colorScheme.secondaryContainer,
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(
                  'Next if completed now',
                  style: theme.textTheme.labelLarge,
                ),
                Text(
                  switch (previewDates) {
                    final dates? => [
                      if (dates['due'] case final String due)
                        'Due ${formatPlannerDate(context, due)}',
                      if (dates['deferred'] case final String deferred)
                        'Deferred ${formatPlannerDate(context, deferred)}',
                    ].join('\n'),
                    null => preview ?? 'Calculating…',
                  },
                  style: previewError || draft.fieldError != null
                      ? TextStyle(color: theme.colorScheme.error)
                      : null,
                ),
              ],
            ),
          ),
        ),
        TextButton(
          onPressed: widget.enabled
              ? () {
                  draft.enabled = false;
                  widget.onChanged();
                }
              : null,
          child: const Text('Remove repetition'),
        ),
      ],
    );
  }
}
