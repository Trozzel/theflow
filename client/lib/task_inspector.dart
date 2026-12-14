import 'package:material_ui/material_ui.dart';

import 'screen_heading.dart';

import 'documents.dart';
import 'inbox_store.dart';
import 'capture_field.dart';
import 'notes.dart';
import 'planner_date_field.dart';
import 'completion_inspector.dart';
import 'repeat_editor.dart';

class TaskDraft {
  TaskDraft(this.task, {Object? fieldSession})
    : fieldSession = fieldSession ?? Object(),
      tags = {...task.tags},
      name = task.name,
      notes = task.notes ?? '',
      due = task.due ?? '',
      deferred = task.deferred ?? '',
      repeat = RepeatDraft(task),
      completion = task.completion;

  final InboxTask task;
  final Object fieldSession;
  final Set<int> tags;
  Set<int> titleTags = {};
  Set<String> newTags = {};
  bool get tagsChanged =>
      tags.length != task.tags.length || !tags.containsAll(task.tags);
  String name;
  String notes;
  bool get notesChanged => (notes.trim().isEmpty ? null : notes) != task.notes;
  String due;
  String deferred;
  final RepeatDraft repeat;
  CompletionSettings completion;

  bool get dirty =>
      tagsChanged ||
      titleTags.isNotEmpty ||
      newTags.isNotEmpty ||
      notesChanged ||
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
    required this.projectPath,
    required this.store,
    required this.dateDefaults,
    required this.tags,
    required this.busy,
    required this.error,
    required this.onChanged,
    required this.onAddTag,
    required this.onMoveProject,
    required this.onClose,
    this.undoButton,
  });

  final TaskDraft draft;
  final String projectPath;
  final InboxStore store;
  final (int, int) dateDefaults;
  final Map<int, String> tags;
  final bool busy;
  final String? error;
  final VoidCallback onChanged;
  final VoidCallback onAddTag;
  final VoidCallback? onMoveProject;
  final VoidCallback onClose;
  final Widget? undoButton;

  Widget dateField(
    PlannerDateKind kind,
    String value,
    ValueChanged<String> update,
  ) {
    return PlannerDateField(
      kind: kind,
      store: store,
      zone: draft.task.timezone,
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
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: ScreenHeading(
            title: 'Task details',
            style: theme.textTheme.titleLarge!,
            navigation: IconButton(
              tooltip: 'Back to tasks',
              onPressed: busy ? null : onClose,
              icon: const Icon(Icons.arrow_back),
            ),
            actions: undoButton,
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            children: [
              _InspectorTaskName(
                draft: draft,
                tags: tags,
                readOnly: busy,
                onChanged: onChanged,
              ),
              const SizedBox(height: 8),
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Project'),
                subtitle: Tooltip(
                  message: projectPath,
                  child: Text(
                    projectPath,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                trailing: IconButton(
                  tooltip: 'Move to project',
                  onPressed: busy ? null : onMoveProject,
                  icon: const Icon(Icons.drive_file_move_outline),
                ),
              ),
              const SizedBox(height: 12),
              NoteEditor(
                note: draft.notes,
                readOnly: busy,
                onChanged: (value) {
                  draft.notes = value;
                  onChanged();
                },
              ),
              if (documentsSupported)
                DocumentList(
                  key: ValueKey(draft.task.id),
                  store: store,
                  taskId: draft.task.id,
                  allowAdd: true,
                ),
              const SizedBox(height: 22),
              Text(
                'Time zone  ${draft.task.timezone}',
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 12),
              dateField(
                PlannerDateKind.due,
                draft.due,
                (value) => draft.due = value,
              ),
              const SizedBox(height: 14),
              dateField(
                PlannerDateKind.deferred,
                draft.deferred,
                (value) => draft.deferred = value,
              ),
              const Divider(height: 30),
              RepeatEditor(
                draft: draft.repeat,
                due: draft.due,
                deferred: draft.deferred,
                store: store,
                dateDefaults: dateDefaults,
                enabled: !busy,
                onChanged: onChanged,
              ),
              const Divider(height: 30),
              Row(
                children: [
                  Expanded(
                    child: Text('Tags', style: theme.textTheme.titleMedium),
                  ),
                  TextButton.icon(
                    onPressed: busy ? null : onAddTag,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add tag'),
                  ),
                ],
              ),
              if (tags.isNotEmpty) ...[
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
              ],
              const SizedBox(height: 20),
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
        if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: Text(
              error!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
      ],
    );
  }
}

class _InspectorTaskName extends StatefulWidget {
  const _InspectorTaskName({
    required this.draft,
    required this.tags,
    required this.readOnly,
    required this.onChanged,
  });

  final TaskDraft draft;
  final Map<int, String> tags;
  final bool readOnly;
  final VoidCallback onChanged;

  @override
  State<_InspectorTaskName> createState() => _InspectorTaskNameState();
}

class _InspectorTaskNameState extends State<_InspectorTaskName> {
  late final name = CaptureDraft()
    ..text.text = widget.draft.name
    ..tags.addAll(widget.draft.titleTags)
    ..newTags.addAll(widget.draft.newTags);

  @override
  void didUpdateWidget(_InspectorTaskName oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draft == widget.draft) return;
    name.tags.clear();
    name.newTags.clear();
    final title = widget.draft.name;
    if (name.text.text != title) {
      name.text.value = TextEditingValue(
        text: title,
        selection: TextSelection.collapsed(offset: title.length),
      );
    }
  }

  @override
  void dispose() {
    name.text.dispose();
    super.dispose();
  }

  void changed() {
    final draft = widget.draft;
    final unchanged =
        name.text.text.trim() == draft.task.name &&
        name.tags.isEmpty &&
        name.newTags.isEmpty;
    final title = name.resolve(widget.tags);
    draft.name = unchanged ? draft.task.name : title.name;
    draft.titleTags = unchanged ? {} : title.tags;
    draft.newTags = {...name.newTags};
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) => CaptureField(
    draft: name,
    projects: const [],
    tags: widget.tags,
    enabled: true,
    readOnly: widget.readOnly,
    decoration: const InputDecoration(
      labelText: 'Name',
      border: OutlineInputBorder(),
    ),
    onChanged: changed,
    onSubmit: changed,
  );
}
