import 'package:material_ui/material_ui.dart';

import 'inbox_store.dart';
import 'planner_date_field.dart';
import 'repeat_editor.dart';

class CompletionControls extends StatelessWidget {
  const CompletionControls({
    super.key,
    required this.settings,
    required this.enabled,
    required this.scope,
    required this.onChanged,
  });

  final CompletionSettings settings;
  final bool enabled;
  final String scope;
  final ValueChanged<CompletionSettings> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      InputDecorator(
        decoration: InputDecoration(
          labelText: '$scope order',
          border: const OutlineInputBorder(),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<CompletionApproach>(
            isExpanded: true,
            isDense: true,
            value: settings.approach,
            items: const [
              DropdownMenuItem(
                value: CompletionApproach.parallel,
                child: Text('Parallel'),
              ),
              DropdownMenuItem(
                value: CompletionApproach.sequential,
                child: Text('Sequential'),
              ),
            ],
            onChanged: enabled
                ? (value) {
                    if (value != null)
                      onChanged(
                        CompletionSettings(value, settings.completeWithLast),
                      );
                  }
                : null,
          ),
        ),
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Complete with last'),
        value: settings.completeWithLast,
        onChanged: enabled
            ? (value) {
                if (value != null)
                  onChanged(CompletionSettings(settings.approach, value));
              }
            : null,
      ),
    ],
  );
}

class ProjectDraft {
  ProjectDraft(this.project)
    : repeat = RepeatDraft(project),
      settings = project.completion,
      name = project.name,
      due = project.due ?? '',
      deferred = project.deferred ?? '';

  final Project project;
  final RepeatDraft repeat;
  CompletionSettings settings;

  String name, due, deferred;
  bool get dirty =>
      repeat.patch['kind'] != 'keep' ||
      settings != project.completion ||
      name.trim() != project.name ||
      due.trim() != (project.due ?? '') ||
      deferred.trim() != (project.deferred ?? '');
}

class ProjectInspector extends StatelessWidget {
  const ProjectInspector({
    super.key,
    required this.draft,
    required this.store,
    required this.busy,
    required this.error,
    required this.onChanged,
    required this.onSave,
    required this.onComplete,
    required this.onDraftChanged,
    required this.onClose,
    this.undoButton,
  });

  final ProjectDraft draft;
  final InboxStore store;
  final bool busy;
  final String? error;
  final ValueChanged<CompletionSettings> onChanged;
  final VoidCallback onSave, onComplete, onDraftChanged;
  final VoidCallback onClose;
  final Widget? undoButton;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
                      'Project details',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (undoButton != null) undoButton!,
                ],
              ),
              const SizedBox(height: 18),
              TextFormField(
                initialValue: draft.name,
                enabled: !busy,
                decoration: const InputDecoration(labelText: 'Project name'),
                onChanged: (value) {
                  draft.name = value;
                  onDraftChanged();
                },
              ),
              const SizedBox(height: 16),
              Text('Time zone  ${draft.project.zone}'),
              PlannerDateField(
                label: 'Due',
                value: draft.due,
                enabled: !busy,
                onChanged: (value) {
                  draft.due = value;
                  onDraftChanged();
                },
              ),
              const SizedBox(height: 12),
              PlannerDateField(
                label: 'Deferred',
                value: draft.deferred,
                enabled: !busy,
                onChanged: (value) {
                  draft.deferred = value;
                  onDraftChanged();
                },
              ),
              const SizedBox(height: 16),
              RepeatEditor(
                draft: draft.repeat,
                due: draft.due,
                deferred: draft.deferred,
                store: store,
                enabled: !busy,
                onChanged: onDraftChanged,
              ),
              CompletionControls(
                settings: draft.settings,
                enabled: !busy,
                scope: 'Task',
                onChanged: onChanged,
              ),
              TextButton.icon(
                onPressed: busy || draft.dirty ? null : onComplete,
                icon: const Icon(Icons.check_circle_outline),
                label: const Text("Complete project…"),
              ),
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 18),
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
                      !busy && draft.dirty && draft.name.trim().isNotEmpty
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
