import 'package:material_ui/material_ui.dart';
import 'inbox_store.dart';
import 'capture_field.dart';
import 'notes.dart';
import 'planner_date_field.dart';

class QuickEntry extends StatefulWidget {
  const QuickEntry({
    super.key,
    required this.store,
    required this.projects,
    required this.tags,
    this.initialDraft,
    this.defaultProject,
  });
  final InboxStore store;
  final List<Project> projects;
  final Map<int, String> tags;
  final CaptureDraft? initialDraft;
  final int? defaultProject;
  @override
  State<QuickEntry> createState() => _QuickEntryState();
}

class _QuickEntryState extends State<QuickEntry> {
  final capture = CaptureDraft();
  String due = '', deferred = '';
  String notes = '';

  @override
  void initState() {
    super.initState();
    if (widget.initialDraft case final draft?) {
      capture.text.text = draft.text.text;
      capture.tags.addAll(draft.tags);
      capture.newTags.addAll(draft.newTags);
      capture.project = draft.project;
    }
  }

  @override
  void dispose() {
    capture.text.dispose();
    super.dispose();
  }

  String? error;

  bool saving = false;
  Future<void> save() async {
    if (capture.text.text.trim().isEmpty || saving) return;
    setState(() => saving = true);
    try {
      await capture.save(
        widget.store,
        widget.projects,
        widget.tags,
        widget.defaultProject ?? Project.inbox.id,
        due: due,
        deferred: deferred,
        notes: notes,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted)
        setState(() {
          error = e is StateError ? e.message : e.toString();
          saving = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: Text(
        widget.initialDraft == null ? 'Quick Entry' : 'New task details',
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              CaptureField(
                draft: capture,
                projects: widget.projects,
                tags: widget.tags,
                enabled: !saving,
                autofocus: true,
                showAssignments: false,
                decoration: const InputDecoration(
                  labelText: 'Task name',
                  hintText: 'Task name, #tag, @project',
                ),
                onChanged: () => setState(() {}),
                onSubmit: save,
              ),
              DropdownButton<int>(
                value:
                    capture.project ??
                    widget.defaultProject ??
                    Project.inbox.id,
                isExpanded: true,
                items: [
                  for (final p in widget.projects)
                    DropdownMenuItem(value: p.id, child: Text(p.name)),
                ],
                onChanged: saving
                    ? null
                    : (p) => setState(() => capture.project = p!),
              ),
              PlannerDateField(
                kind: PlannerDateKind.due,
                store: widget.store,
                value: due,
                enabled: !saving,
                onChanged: (s) => setState(() => due = s),
              ),
              PlannerDateField(
                kind: PlannerDateKind.deferred,
                store: widget.store,
                value: deferred,
                enabled: !saving,
                onChanged: (s) => setState(() => deferred = s),
              ),
              NoteEditor(
                note: notes,
                readOnly: saving,
                onChanged: (text) => setState(() => notes = text),
              ),
              if (widget.tags.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final t in widget.tags.entries)
                      FilterChip(
                        label: Text(t.value),
                        selected: capture.tags.contains(t.key),
                        onSelected: saving
                            ? null
                            : (on) => setState(
                                () => on
                                    ? capture.tags.add(t.key)
                                    : capture.tags.remove(t.key),
                              ),
                      ),
                  ],
                ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: saving || capture.text.text.trim().isEmpty ? null : save,
          child: const Text('Create'),
        ),
      ],
    ),
  );
}
