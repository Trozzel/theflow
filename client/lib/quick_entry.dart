import 'package:material_ui/material_ui.dart';
import 'inbox_store.dart';
import 'planner_date_field.dart';

class QuickEntry extends StatefulWidget {
  const QuickEntry({
    super.key,
    required this.store,
    required this.projects,
    required this.tags,
  });
  final InboxStore store;
  final List<Project> projects;
  final Map<int, String> tags;
  @override
  State<QuickEntry> createState() => _QuickEntryState();
}

class _QuickEntryState extends State<QuickEntry> {
  String name = '', due = '', deferred = '';
  String? error;
  int project = Project.inbox.id;
  final tags = <int>{};
  bool saving = false;
  Future<void> save() async {
    if (name.trim().isEmpty || saving) return;
    setState(() => saving = true);
    try {
      await widget.store.quickEntry(name.trim(), project, due, deferred, tags);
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
      title: const Text('Quick Entry'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              TextField(
                autofocus: true,
                enabled: !saving,
                decoration: const InputDecoration(labelText: 'Task name'),
                onChanged: (s) => setState(() => name = s),
                onSubmitted: (_) => save(),
              ),
              DropdownButton<int>(
                value: project,
                isExpanded: true,
                items: [
                  for (final p in widget.projects)
                    DropdownMenuItem(value: p.id, child: Text(p.name)),
                ],
                onChanged: saving ? null : (p) => setState(() => project = p!),
              ),
              PlannerDateField(
                label: 'Due',
                value: due,
                enabled: !saving,
                onChanged: (s) => setState(() => due = s),
              ),
              PlannerDateField(
                label: 'Deferred',
                value: deferred,
                enabled: !saving,
                onChanged: (s) => setState(() => deferred = s),
              ),
              if (widget.tags.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final t in widget.tags.entries)
                      FilterChip(
                        label: Text(t.value),
                        selected: tags.contains(t.key),
                        onSelected: saving
                            ? null
                            : (on) => setState(
                                () => on ? tags.add(t.key) : tags.remove(t.key),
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
          onPressed: saving || name.trim().isEmpty ? null : save,
          child: const Text('Create'),
        ),
      ],
    ),
  );
}
