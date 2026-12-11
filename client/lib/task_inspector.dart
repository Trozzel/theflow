import 'package:material_ui/material_ui.dart';

import 'inbox_store.dart';
import 'planner_date_field.dart';
import 'completion_inspector.dart';
import 'repeat_editor.dart';

class TaskDraft {
  TaskDraft(this.task)
    : tags = {...task.tags},
      name = task.name,
      due = task.due ?? '',
      deferred = task.deferred ?? '',
      repeat = RepeatDraft(task),
      completion = task.completion;

  final InboxTask task;
  final Set<int> tags;
  bool get tagsChanged =>
      tags.length != task.tags.length || !tags.containsAll(task.tags);
  String name;
  String due;
  String deferred;
  final RepeatDraft repeat;
  CompletionSettings completion;

  bool get dirty =>
      tagsChanged ||
      name.trim() != task.name ||
      due.trim() != (task.due ?? '') ||
      deferred.trim() != (task.deferred ?? '') ||
      repeat.patch['kind'] != 'keep' ||
      completion != task.completion;
}

class TaskInspector extends StatelessWidget {
  const TaskInspector({
    super.key,
    required this.draft,
    required this.store,
    required this.tags,
    required this.busy,
    required this.error,
    required this.onChanged,
    required this.onSave,
    required this.onClose,
    this.undoButton,
  });

  final TaskDraft draft;
  final InboxStore store;
  final Map<int, String> tags;
  final bool busy;
  final String? error;
  final VoidCallback onChanged;
  final VoidCallback onSave;
  final VoidCallback onClose;
  final Widget? undoButton;

  Widget dateField(String label, String value, ValueChanged<String> update) {
    return PlannerDateField(
      label: label,
      value: value,
      enabled: !busy,
      onChanged: (text) {
        update(text);
        onChanged();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Back to tasks',
                    onPressed: busy ? null : onClose,
                    icon: const Icon(Icons.arrow_back),
                  ),
                  Expanded(
                    child: Text(
                      'Task details',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  if (undoButton != null) undoButton!,
                ],
              ),
              const SizedBox(height: 18),
              TextFormField(
                initialValue: draft.name,
                enabled: !busy,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) {
                  draft.name = value;
                  onChanged();
                },
              ),
              const SizedBox(height: 22),
              Text(
                'Time zone  ${draft.task.timezone}',
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 12),
              dateField('Due', draft.due, (value) => draft.due = value),
              const SizedBox(height: 14),
              dateField(
                'Deferred',
                draft.deferred,
                (value) => draft.deferred = value,
              ),
              const Divider(height: 30),
              RepeatEditor(
                draft: draft.repeat,
                due: draft.due,
                deferred: draft.deferred,
                store: store,
                enabled: !busy,
                onChanged: onChanged,
              ),
              const Divider(height: 30),
              if (tags.isNotEmpty) ...[
                Text('Tags', style: theme.textTheme.titleMedium),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final tag in tags.entries)
                      FilterChip(
                        label: Text(tag.value),
                        selected: draft.tags.contains(tag.key),
                        onSelected: busy
                            ? null
                            : (selected) {
                                if (selected) {
                                  draft.tags.add(tag.key);
                                } else {
                                  draft.tags.remove(tag.key);
                                }
                                onChanged();
                              },
                      ),
                  ],
                ),
                const SizedBox(height: 20),
              ],
              CompletionControls(
                settings: draft.completion,
                enabled: !busy,
                scope: 'Subtask',
                onChanged: (value) {
                  draft.completion = value;
                  onChanged();
                },
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (error != null) ...[
                const SizedBox(height: 12),
                Text(error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: busy ? null : onClose,
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed:
                        !busy &&
                            draft.dirty &&
                            draft.name.trim().isNotEmpty &&
                            draft.repeat.fieldError == null
                        ? onSave
                        : null,
                    child: const Text('Save'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
