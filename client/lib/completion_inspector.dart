import 'package:material_ui/material_ui.dart';

import 'entry_capitalization.dart';
import 'inbox_store.dart';
import 'notes.dart';
import 'planner_date_field.dart';
import 'repeat_editor.dart';
import 'screen_heading.dart';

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
  ProjectDraft(this.project, {Object? fieldSession})
    : fieldSession = fieldSession ?? Object(),
      repeat = RepeatDraft(project),
      settings = project.completion,
      name = project.name,
      notes = project.notes ?? '',
      due = project.due ?? '',
      deferred = project.deferred ?? '';

  final Project project;
  final Object fieldSession;
  final RepeatDraft repeat;
  CompletionSettings settings;

  String name, notes, due, deferred;
  bool get notesChanged =>
      (notes.trim().isEmpty ? null : notes) != project.notes;
  bool get dirty =>
      repeat.patch['kind'] != 'keep' ||
      notesChanged ||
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
    required this.dateDefaults,
    required this.busy,
    required this.error,
    required this.onChanged,
    required this.onComplete,
    required this.onDraftChanged,
    required this.onClose,
    this.undoButton,
  });

  final ProjectDraft draft;
  final InboxStore store;
  final (int, int) dateDefaults;
  final bool busy;
  final String? error;
  final ValueChanged<CompletionSettings> onChanged;
  final VoidCallback onComplete, onDraftChanged;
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
              ScreenHeading(
                title: 'Project details',
                style: Theme.of(context).textTheme.titleLarge!,
                navigation: IconButton(
                  tooltip: 'Back to tasks',
                  onPressed: busy ? null : onClose,
                  icon: const Icon(Icons.arrow_back),
                ),
                actions: undoButton,
              ),
              const SizedBox(height: 18),
              TextFormField(
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: initialCapitalization,
                initialValue: draft.name,
                readOnly: busy,
                decoration: const InputDecoration(labelText: 'Project name'),
                onChanged: (value) {
                  draft.name = value;
                  onDraftChanged();
                },
              ),
              const SizedBox(height: 12),
              NoteEditor(
                note: draft.notes,
                readOnly: busy,
                onChanged: (value) {
                  draft.notes = value;
                  onDraftChanged();
                },
              ),
              const SizedBox(height: 16),
              Text('Time zone  ${draft.project.zone}'),
              PlannerDateField(
                kind: PlannerDateKind.due,
                store: store,
                zone: draft.project.zone,
                value: draft.due,
                enabled: !busy,
                onChanged: (value) {
                  draft.due = value;
                  onDraftChanged();
                },
              ),
              const SizedBox(height: 12),
              PlannerDateField(
                kind: PlannerDateKind.deferred,
                store: store,
                zone: draft.project.zone,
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
                dateDefaults: dateDefaults,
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
      if (error != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
    ],
  );
}
