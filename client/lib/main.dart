import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'inbox_store.dart';
import 'project_order_icon.dart';
import 'row_menu.dart';
import 'quick_entry.dart';
import 'capture_field.dart';
import 'completion_inspector.dart';
import 'task_inspector.dart';
import 'inline_task_name.dart';
import 'workspace_sidebar.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TheFlowApp());
}

class TheFlowApp extends StatefulWidget {
  const TheFlowApp({super.key, this.openDatabase = openStore});
  final Future<InboxStore> Function() openDatabase;
  @override
  State<TheFlowApp> createState() => _TheFlowAppState();
}

class _TheFlowAppState extends State<TheFlowApp> {
  ThemeMode mode = ThemeMode.system;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'TheFlow',
    debugShowCheckedModeBanner: false,
    themeMode: mode,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: _pine, surface: _paper),
      scaffoldBackgroundColor: _paper,
    ),
    darkTheme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff94cfad),
        brightness: Brightness.dark,
        surface: const Color(0xff15231f),
      ),
    ),
    home: Inbox(
      openStore: widget.openDatabase,
      onAppearance: (value) {
        if (value != mode) setState(() => mode = value);
      },
    ),
  );
}

Future<InboxStore> openStore() async {
  final directory = await getApplicationSupportDirectory();
  await directory.create(recursive: true);
  return InboxStore(directory.uri.resolve('tasks.sqlite').toFilePath());
}

const _pine = Color(0xff245647);
const _paper = Color(0xfffaf9f5);
const _inspectorWidth = 320.0;
const _minSidebarWidth = 180.0;
const _maxSidebarWidth = 420.0;
const _minTaskPaneWidth = 400.0;

class Inbox extends StatefulWidget {
  const Inbox({super.key, required this.openStore, this.onAppearance});
  final ValueChanged<ThemeMode>? onAppearance;
  final Future<InboxStore> Function() openStore;

  @override
  State<Inbox> createState() => _InboxState();
}

class _InboxState extends State<Inbox> {
  double sidebarWidth = 216;
  ThemeMode appearance = ThemeMode.system;
  bool appearanceLoaded = false;
  bool nativeToolbar = false;
  static const windowToolbar = MethodChannel('theflow/window_toolbar');

  Future<void> configureToolbar() async {
    try {
      final available = await windowToolbar.invokeMethod<bool>(
        'configure',
        appearance.name,
      );
      if (mounted && available == true && !nativeToolbar)
        setState(() => nativeToolbar = true);
    } on MissingPluginException {
      // Platforms without a window toolbar use the sidebar controls.
    }
  }

  Future<void> handleToolbar(MethodCall call) async {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    switch (call.method) {
      case 'newTask':
        await quickEntry();
      case 'search':
        await selectView('Search');
      case 'selectAppearance':
        await setAppearance(ThemeMode.values.byName(call.arguments as String));
    }
  }

  final rowKeys = <String, GlobalKey>{};
  String? selectedRow, selectedTaskId;
  final projectSettingsFocus = FocusNode();
  ColorScheme get colors => Theme.of(context).colorScheme;
  String? view;
  List<ProjectReview> reviews = [];
  int? reviewProjectId;
  List<WorkspaceTag> tagList = [];
  Map<int, String> tags = {};
  int? tagFilter;
  bool untaggedOnly = false;
  int forecastWeek = 0;
  List<HistoryTask> history = [];
  String historyFilter = 'All';
  final searchText = TextEditingController();
  final searchFocus = FocusNode();
  bool searchPending = false;
  Timer? clock;
  final captureDraft = CaptureDraft();
  InboxStore? store;
  List<InboxTask> tasks = [];
  Project? selectedProject;
  List<SidebarEntry> sidebarEntries = [];
  final collapsedFolders = <int>{};
  final collapsedTags = <int>{};

  List<Project> get projects => [
    Project.inbox,
    for (final entry in sidebarEntries)
      if (entry.project case final project?) project,
  ];

  Project? get outlineProject => switch (view) {
    null => Project.inbox,
    'Projects' => selectedProject,
    'Review' => projects.where((p) => p.id == reviewProjectId).firstOrNull,
    _ => null,
  };
  bool get hasListPane =>
      view == 'Projects' || view == 'Tags' || view == 'Review';

  List<ProjectReview> get dueReviews => reviews.where((r) => r.due).toList();

  TaskDraft? draft;
  ProjectDraft? projectDraft;
  final collapsed = <String>{};

  bool get hasUnsavedChanges =>
      draft?.dirty == true || projectDraft?.dirty == true;

  List<({InboxTask task, int depth})> outline({bool includeCollapsed = false}) {
    final children = <int?, List<InboxTask>>{};
    for (final task in tasks) {
      (children[task.parent] ??= []).add(task);
    }
    final rows = <({InboxTask task, int depth})>[];
    void visit(int? parent, int depth) {
      for (final task in children[parent] ?? const <InboxTask>[]) {
        rows.add((task: task, depth: depth));
        if (includeCollapsed || !collapsed.contains(task.id))
          visit(task.key, depth + 1);
      }
    }

    visit(null, 0);
    return rows;
  }

  late final lifecycle = AppLifecycleListener(
    onResume: () {
      if (!hasUnsavedChanges) refresh();
    },
  );
  bool canUndo = false;
  bool canRedo = false;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    windowToolbar.setMethodCallHandler(handleToolbar);
    lifecycle;
    refresh();
  }

  @override
  void dispose() {
    windowToolbar.setMethodCallHandler(null);
    clock?.cancel();
    lifecycle.dispose();
    searchText.dispose();
    searchFocus.dispose();
    projectSettingsFocus.dispose();
    captureDraft.text.dispose();
    super.dispose();
  }

  Future<void> refresh([Future<void> Function(InboxStore)? action]) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final db = store ??= await widget.openStore();
      if (!appearanceLoaded) {
        final stored = ThemeMode.values.byName(await db.appearance());
        if (!mounted) return;
        appearance = stored;
        appearanceLoaded = true;
        widget.onAppearance?.call(stored);
        await configureToolbar();
      }
      if (action != null) await action(db);
      final updatedTags = await db.listTags();
      final entries = await db.sidebar();
      final workspaceProjects = entries
          .map((entry) => entry.project)
          .whereType<Project>();
      final project =
          workspaceProjects
              .where((p) => p.id == selectedProject?.id)
              .firstOrNull ??
          workspaceProjects.firstOrNull;
      final query = searchText.text;
      final updatedHistory = view == 'History'
          ? await db.history()
          : const <HistoryTask>[];
      final reviewRows = view == 'Review'
          ? await db.reviews()
          : const <ProjectReview>[];
      final review =
          reviewRows.where((r) => r.projectId == reviewProjectId).firstOrNull ??
          reviewRows.where((r) => r.due).firstOrNull;
      final outline = switch (view) {
        null => Project.inbox,
        'Projects' => project,
        'Review' =>
          workspaceProjects.where((p) => p.id == review?.projectId).firstOrNull,
        _ => null,
      };
      final updated = switch (view) {
        null || 'Projects' || 'Review' =>
          outline == null ? const <InboxTask>[] : await db.list(outline.id),
        'History' => const <InboxTask>[],
        final value => await db.planning(
          value.toLowerCase(),
          week: forecastWeek,
          query: query,
        ),
      };
      final redoAvailable = await db.canRedo();
      final undoAvailable = await db.canUndo();
      if (mounted)
        setState(() {
          final current = draft;
          if (current != null && !current.dirty) {
            final task = updated
                .where((t) => t.id == current.task.id)
                .firstOrNull;
            draft = task == null ? null : TaskDraft(task);
          }
          final settings = projectDraft;
          if (settings != null && !settings.dirty) {
            projectDraft = outline != null && outline.id == settings.project.id
                ? ProjectDraft(outline)
                : null;
          }
          history = updatedHistory;
          reviews = reviewRows;
          selectedProject = project;
          reviewProjectId = review?.projectId;
          canUndo = undoAvailable;
          canRedo = redoAvailable;
          tagList = updatedTags;
          tags = {for (final tag in updatedTags) tag.id: tag.name};
          if (!tags.containsKey(tagFilter)) tagFilter = null;
          tasks = view == 'Search' && query != searchText.text ? [] : updated;
          sidebarEntries = entries;
          rowKeys.removeWhere(
            (id, key) => key.currentContext == null && id != selectedRow,
          );
        });
    } catch (e) {
      if (mounted)
        setState(() => error = e is StateError ? e.message : e.toString());
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (searchPending) {
          searchPending = false;
          if (view == 'Search') await refresh();
        }
      }
    }
  }

  Future<void> quickEntry() async {
    if (busy || store == null || ModalRoute.of(context)?.isCurrent != true)
      return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => QuickEntry(store: store!, projects: projects, tags: tags),
    );
    if (mounted && saved == true) await refresh();
  }

  void capture() {
    final text = captureDraft.text.text.trim();
    final project = outlineProject;
    if (text.isEmpty || project == null) return;
    refresh((db) async {
      await captureDraft.save(db, projects, tags, project.id);
      if (mounted) captureDraft.clear();
    });
  }

  Future<bool> allowDiscard() async {
    if (!hasUnsavedChanges) return true;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Discard unsaved changes?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep editing'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Discard'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Widget inspectable(InboxTask task, String row, Widget child) {
    if (!task.active) return child;
    final key = rowKeys.putIfAbsent(row, () => GlobalKey());
    void remember() {
      selectedRow = row;
      selectedTaskId = task.id;
    }

    return Focus(
      skipTraversal: true,
      onFocusChange: (focused) {
        if (focused) remember();
      },
      child: Listener(key: key, onPointerDown: (_) => remember(), child: child),
    );
  }

  void toggleDetails() {
    if (busy || ModalRoute.of(context)?.isCurrent != true) return;
    if (draft != null || projectDraft != null) {
      closeInspector();
      return;
    }
    final task = tasks
        .where((t) => t.id == selectedTaskId && t.active)
        .firstOrNull;
    if (task != null && rowKeys[selectedRow]?.currentContext != null) {
      selectTask(task);
    } else if (outlineProject case final project?
        when project.id != Project.inbox.id) {
      openProjectInspector();
    }
  }

  Future<void> selectTask(InboxTask task) async {
    if (busy || draft?.task.id == task.id || !await allowDiscard() || !mounted)
      return;
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    setState(() {
      projectDraft = null;
      draft = TaskDraft(task);
      error = null;
    });
  }

  Future<void> closeInspector() async {
    if (busy || !await allowDiscard() || !mounted) return;
    final wasProject = projectDraft != null;
    setState(() {
      draft = null;
      projectDraft = null;
      error = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final row = rowKeys[selectedRow]?.currentContext;
      if (wasProject) {
        projectSettingsFocus.requestFocus();
      } else if (row != null) {
        Focus.of(row).requestFocus();
      }
    });
  }

  Future<void> saveTask() async {
    final editing = draft;
    if (busy ||
        editing == null ||
        !editing.dirty ||
        editing.name.trim().isEmpty)
      return;
    await refresh((db) async {
      await db.edit(
        editing.task,
        editing.name.trim(),
        editing.due,
        editing.deferred,
        tags: editing.tagsChanged ? editing.tags : null,
        repeat: editing.repeat.patch,
        completion: editing.completion != editing.task.completion
            ? editing.completion
            : null,
      );
      draft = TaskDraft(editing.task);
    });
  }

  Future<void> openProjectInspector() async {
    final project = outlineProject;
    if (busy ||
        project == null ||
        project.id == Project.inbox.id ||
        projectDraft != null ||
        !await allowDiscard() ||
        !mounted)
      return;
    setState(() {
      draft = null;
      selectedRow = null;
      selectedTaskId = null;
      projectDraft = ProjectDraft(project);
      error = null;
    });
  }

  Future<void> deleteSidebarEntry(SidebarEntry entry) async {
    if (busy || hasUnsavedChanges) return;
    final folder = entry.folder != null;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Delete “${entry.name}”?'),
        content: Text(
          folder
              ? 'This deletes the folder and all its subfolders, projects, and tasks. You can undo this deletion.'
              : 'This deletes the project and all its tasks, including completed and dropped tasks. You can undo this deletion.',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(folder ? 'Delete folder' : 'Delete project'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted)
      await refresh((db) => db.deleteSidebarEntry(entry));
  }

  Future<void> deleteTask(String id, String name) async {
    if (busy || !await allowDiscard() || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Delete “$name”?'),
        content: const Text(
          'This removes the task and any subtasks, including completed or dropped subtasks. You can undo this deletion.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted)
      await refresh((db) async {
        await db.deleteTask(id);
        draft = null;
      });
  }

  Widget taskTitle(InboxTask task) => task.active
      ? InlineTaskName(
          key: ValueKey(task.id),
          name: task.name,
          enabled: !busy && !hasUnsavedChanges,
          save: (value) async {
            if (busy || hasUnsavedChanges) return false;
            await refresh((db) => db.renameTask(task.id, value));
            return error == null;
          },
        )
      : Text(task.name);

  Future<void> dropTask(InboxTask task) async {
    if (task.hasActiveChildren) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text('Drop ${task.name}?'),
          content: const Text(
            'The task and its active subtasks will move to History.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Drop task'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await refresh((db) => db.dropTask(task.id));
  }

  Future<void> completeProject() async {
    final project = projectDraft?.project;
    if (project == null || busy || hasUnsavedChanges) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Complete ${project.name}?'),
        content: const Text(
          'The project and its active tasks will be marked completed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Complete project'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted)
      await refresh((db) async {
        await db.completeProject(project.id);
        projectDraft = null;
      });
  }

  Future<void> saveProjectSettings() async {
    final editing = projectDraft;
    if (busy || editing == null || !editing.dirty) return;
    await refresh((db) async {
      await db.editProject(
        editing.project,
        editing.name,
        editing.due,
        editing.deferred,
        editing.settings,
        editing.repeat.patch,
      );
      projectDraft = ProjectDraft(editing.project);
    });
  }

  Future<void> undo({bool redo = false}) async {
    if (busy ||
        !(redo ? canRedo : canUndo) ||
        !await allowDiscard() ||
        !mounted)
      return;
    await refresh((db) async {
      final reverted = redo ? await db.redo() : await db.undo();
      if (reverted && hasUnsavedChanges) {
        draft = null;
        projectDraft = null;
      }
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              redo
                  ? (reverted ? 'Action redone' : 'Nothing to redo')
                  : (reverted ? 'Action undone' : 'Nothing to undo'),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
    });
  }

  Future<String?> askName(
    String title,
    String label, {
    String initial = '',
    String action = 'Create',
  }) {
    var value = initial;
    return showDialog<String>(
      context: context,
      builder: (dialog) {
        void submit() {
          if (value.trim().isNotEmpty) Navigator.pop(dialog, value.trim());
        }

        return AlertDialog(
          title: Text(title),
          content: TextFormField(
            autofocus: true,
            initialValue: initial,
            decoration: InputDecoration(labelText: label),
            onChanged: (text) => value = text,
            onFieldSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(onPressed: submit, child: Text(action)),
          ],
        );
      },
    );
  }

  Future<void> newProject(int? parent) async {
    if (!await allowDiscard() || !mounted) return;
    final title = await askName('New project', 'Project name');
    if (title == null || !mounted) return;
    await refresh((db) async {
      selectedRow = null;
      selectedTaskId = null;
      view = 'Projects';
      clock?.cancel();
      selectedProject = await db.createProject(title, parent);
      collapsedFolders.remove(parent);
      projectDraft = null;
      draft = null;
      tasks = [];
      captureDraft.clear();
    });
  }

  Future<void> newFolder(int? parent) async {
    final title = await askName(
      parent == null ? 'New folder' : 'New subfolder',
      'Folder name',
    );
    if (title == null || !mounted) return;
    await refresh((db) async {
      await db.createFolder(title, parent);
      collapsedFolders.remove(parent);
    });
  }

  Future<void> renameFolder(SidebarEntry entry) async {
    final title = await askName(
      'Rename folder',
      'Folder name',
      initial: entry.name,
      action: 'Rename',
    );
    if (title == null || title == entry.name || !mounted) return;
    await refresh((db) => db.renameFolder(entry.folder!, title));
  }

  Future<void> moveSidebar(
    SidebarEntry entry,
    SidebarDestination destination,
    int? parent,
  ) async {
    if (hasUnsavedChanges) return;
    await refresh((db) async {
      await db.moveSidebar(entry.id, destination);
      collapsedFolders.remove(parent);
    });
  }

  Future<void> moveProject(InboxTask task) async {
    final destination = await showDialog<Project>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('Move to project'),
        children: [
          for (final p in projects.where((p) => p.id != task.project))
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, p),
              child: Text(
                sidebarEntries
                        .where((entry) => entry.project?.id == p.id)
                        .firstOrNull
                        ?.path ??
                    p.name,
              ),
            ),
        ],
      ),
    );
    if (destination == null || !mounted) return;
    await refresh((db) => db.move(task, destination.id));
  }

  Future<void> addSubtask(InboxTask parent) async {
    var title = '';
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) {
        void submit() {
          if (title.trim().isNotEmpty) Navigator.pop(dialog, title.trim());
        }

        return AlertDialog(
          title: const Text('Add subtask'),
          content: TextField(
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Name'),
            onChanged: (value) => title = value,
            onSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(onPressed: submit, child: const Text('Add')),
          ],
        );
      },
    );
    if (result == null || !mounted) return;
    await refresh((db) async {
      await db.capture(result, parent.project, parent.key);
      collapsed.remove(parent.id);
    });
  }

  List<({InboxTask task, int depth})> parentsFor(InboxTask task) {
    final excluded = <int>{task.key};
    final candidates = <({InboxTask task, int depth})>[];
    for (final row in outline(includeCollapsed: true)) {
      if (excluded.contains(row.task.key) ||
          excluded.contains(row.task.parent)) {
        excluded.add(row.task.key);
      } else if (row.task.active && row.task.key != task.parent) {
        candidates.add(row);
      }
    }
    return candidates;
  }

  Future<void> moveUnder(InboxTask task) async {
    final destination = await showDialog<InboxTask>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('Move under task'),
        children: [
          for (final row in parentsFor(task))
            SimpleDialogOption(
              padding: EdgeInsets.fromLTRB(
                24 + (row.depth.clamp(0, 6) * 12),
                10,
                24,
                10,
              ),
              onPressed: () => Navigator.pop(dialog, row.task),
              child: Text(row.task.name),
            ),
        ],
      ),
    );
    if (destination == null || !mounted) return;
    await refresh((db) async {
      await db.move(task, task.project, null, destination.key);
      collapsed.remove(destination.id);
    });
  }

  List<InboxTask> siblings(InboxTask task) =>
      tasks.where((other) => other.parent == task.parent).toList();

  void reorder(InboxTask task, InboxTask target) {
    if (busy || hasUnsavedChanges || task.id == target.id) return;
    refresh((db) => db.move(task, task.project, target.position, task.parent));
  }

  void reorderOutline(
    List<({InboxTask task, int depth})> rows,
    int from,
    int to,
  ) {
    final task = rows[from].task;
    final group = siblings(task);
    final visibleAfterRemoval = [...rows]..removeAt(from);
    final position = visibleAfterRemoval
        .take(to)
        .where((row) => row.task.parent == task.parent)
        .length;
    reorder(task, group[position.clamp(0, group.length - 1)]);
  }

  Future<void> selectView(String? value, {Project? project}) async {
    if (busy ||
        (value == view &&
            value != 'Search' &&
            (project == null || project.id == selectedProject?.id)) ||
        !await allowDiscard() ||
        !mounted) {
      return;
    }
    await refresh((_) async {
      tasks = [];
      history = [];
      selectedRow = null;
      selectedTaskId = null;
      view = value;
      if (project != null) selectedProject = project;
      captureDraft.clear();
      forecastWeek = 0;
      draft = null;
      projectDraft = null;
      clock?.cancel();
      if (value != null && value != 'Projects')
        clock = Timer.periodic(const Duration(seconds: 30), (_) {
          if (!busy && !hasUnsavedChanges) refresh();
        });
    });
    if (mounted && value == 'Search') searchFocus.requestFocus();
  }

  Future<void> setAppearance(ThemeMode mode) async {
    if (busy || store == null) return;
    try {
      await store!.setAppearance(mode.name);
      if (!mounted) return;
      setState(() => appearance = mode);
      widget.onAppearance?.call(mode);
      if (nativeToolbar) await configureToolbar();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Widget perspectiveRail(BuildContext context, {required bool drawer}) =>
      PerspectiveRail(
        view: view,
        enabled: !busy && store != null,
        nativeToolbar: nativeToolbar,
        appearance: appearance,
        onAppearance: setAppearance,
        onQuickEntry: () {
          if (drawer) Navigator.pop(context);
          quickEntry();
        },
        onView: (value) {
          if (drawer &&
              value != 'Projects' &&
              value != 'Tags' &&
              value != 'Review') {
            Navigator.pop(context);
          }
          selectView(value);
        },
      );

  Widget listPane(BuildContext context, {required bool drawer}) {
    if (view == 'Review') {
      return ReviewSidebar(
        reviews: reviews,
        selectedId: reviewProjectId,
        enabled: !busy && store != null,
        onSelect: (review) {
          if (drawer) Navigator.pop(context);
          selectReview(review);
        },
      );
    }
    return sidebar(context, drawer);
  }

  Widget sidebar(BuildContext context, bool drawer) => WorkspaceSidebar(
    entries: sidebarEntries,
    showTags: view == 'Tags',
    tags: tagList,
    selectedTag: tagFilter,
    untaggedOnly: untaggedOnly,
    onEditTag: editTag,
    onTagAction: tagAction,
    onReorderTag: (tag, anchor, after) =>
        refresh((db) => db.reorderTag(tag, anchor, after)),
    collapsedTags: collapsedTags,
    onToggleTag: (id) => setState(() {
      if (!collapsedTags.remove(id)) collapsedTags.add(id);
    }),
    onTag: (id, {untagged = false}) async {
      if (busy || !await allowDiscard() || !mounted) return;
      if (drawer && context.mounted) Navigator.pop(context);
      setState(() {
        selectedRow = null;
        selectedTaskId = null;
        tagFilter = id;
        untaggedOnly = untagged;
        draft = null;
      });
    },
    selectedProject: selectedProject?.id ?? -1,
    collapsed: collapsedFolders,
    enabled: !busy && store != null,
    canOrganize: !busy && store != null && !hasUnsavedChanges,
    onSelect: (project) {
      if (drawer) Navigator.pop(context);
      selectView('Projects', project: project);
    },
    onNewFolder: newFolder,
    onNewProject: (parent) {
      if (drawer) Navigator.pop(context);
      newProject(parent);
    },
    onRename: renameFolder,
    onDelete: deleteSidebarEntry,
    onToggle: (folder) => setState(() {
      if (!collapsedFolders.remove(folder)) collapsedFolders.add(folder);
    }),
    onMove: moveSidebar,
  );

  Widget taskRow(int index, InboxTask task, int depth) {
    final group = siblings(task);
    final position = group.indexOf(task);
    final hasChildren = tasks.any((other) => other.parent == task.key);
    final canChange = task.active && !busy && !hasUnsavedChanges;
    final availability = switch (task.reason) {
      'sequence' => 'Blocked by ${task.blocker}',
      'deferred' =>
        task.blocker == null ? 'Deferred' : 'Deferred by ${task.blocker}',
      'inactive' => task.active ? 'Inactive parent' : 'Finished group',
      _ => task.hasActiveChildren ? 'Finish subtasks first' : null,
    };
    final details = [
      if (availability != null) availability,
      if (task.due != null) 'Due ${task.due}',
      if (task.deferred != null) 'Deferred ${task.deferred}',
    ];
    final menu = PopupMenuButton<String>(
      enabled: canChange,
      tooltip: 'Actions for ${task.name}',
      icon: const Icon(Icons.more_horiz, size: 21),
      onSelected: (action) {
        switch (action) {
          case 'details':
            selectTask(task);
          case 'delete':
            deleteTask(task.id, task.name);
          case 'drop':
            dropTask(task);
          case 'child':
            addSubtask(task);
          case 'nest':
            moveUnder(task);
          case 'out':
            refresh((db) => db.moveOut(task));
          case 'move':
            moveProject(task);
          case 'up':
            reorder(task, group[position - 1]);
          case 'down':
            reorder(task, group[position + 1]);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'details', child: Text('Task details')),
        const PopupMenuItem(value: 'delete', child: Text('Delete task…')),
        PopupMenuItem(
          value: 'drop',
          child: Text(
            task.hasActiveChildren ? 'Drop task and subtasks…' : 'Drop task',
          ),
        ),
        const PopupMenuItem(value: 'child', child: Text('Add subtask…')),
        PopupMenuItem(
          value: 'nest',
          enabled: parentsFor(task).isNotEmpty,
          child: const Text('Move under task…'),
        ),
        PopupMenuItem(
          value: 'out',
          enabled: task.parent != null,
          child: const Text('Move out one level'),
        ),
        PopupMenuItem(
          value: 'move',
          enabled: projects.length > 1,
          child: const Text('Move to project…'),
        ),
        PopupMenuItem(
          value: 'up',
          enabled: position > 0,
          child: const Text('Move up'),
        ),
        PopupMenuItem(
          value: 'down',
          enabled: position + 1 < group.length,
          child: const Text('Move down'),
        ),
      ],
    );
    return RowMenu(
      key: ValueKey(task.id),
      menu: menu,
      child: inspectable(
        task,
        task.id,
        ListTile(
          onTap: !busy && task.active ? () => selectTask(task) : null,
          selected: draft?.task.id == task.id,
          subtitle: details.isEmpty ? null : Text(details.join(' · ')),
          contentPadding: EdgeInsets.only(
            left: 8 + depth.clamp(0, 5) * 14,
            right: 8,
          ),
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasChildren)
                IconButton(
                  tooltip:
                      '${collapsed.contains(task.id) ? 'Expand' : 'Collapse'} ${task.name}',
                  onPressed: () => setState(() {
                    if (!collapsed.remove(task.id)) collapsed.add(task.id);
                  }),
                  icon: Icon(
                    collapsed.contains(task.id)
                        ? Icons.chevron_right
                        : Icons.expand_more,
                    size: 19,
                  ),
                )
              else
                const SizedBox(width: 40),
              IconButton(
                tooltip: 'Complete ${task.name}',
                color: colors.primary,
                onPressed: canChange && !task.hasActiveChildren
                    ? () => refresh((db) => db.complete(task.id))
                    : null,
                icon: Icon(
                  task.active
                      ? Icons.radio_button_unchecked
                      : Icons.check_circle_outline,
                  size: 21,
                ),
              ),
            ],
          ),
          title: taskTitle(task),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (task.active) flagButton(task),
              menu,
              ReorderableDragStartListener(
                index: index,
                enabled: canChange && group.length > 1,
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(
                      Icons.drag_indicator,
                      size: 18,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> tagAction(WorkspaceTag tag, String action) async {
    if (action == 'child') return editTag(null, parent: tag.id);
    if (action == 'rename') return editTag(tag.id);
    if (action == 'delete')
      return refresh((db) => db.organizeTag(tag.id, delete: true));
    final excluded = {tag.id};
    // Exclude the tag and its descendants from the list of destinations.
    final parents = {for (final item in tagList) item.id: item.parent};
    bool allowed(int id) {
      final seen = <int>{};
      int? current = id;
      while (current != null && seen.add(current)) {
        if (excluded.contains(current)) return false;
        current = parents[current];
      }
      return current == null;
    }

    final destination = await showDialog<int>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text('Move ${tag.name}'),
        children: [
          for (final item in {
            0: 'Top level',
            for (final t in tagList)
              if (allowed(t.id)) t.id: t.name,
          }.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, item.key),
              child: Text(item.value),
            ),
        ],
      ),
    );
    if (mounted && destination != null)
      await refresh(
        (db) => db.organizeTag(
          tag.id,
          parent: destination == 0 ? null : destination,
        ),
      );
  }

  Future<void> editTag(int? id, {int? parent}) async {
    final value = await askName(
      id == null ? 'New tag' : 'Rename tag',
      'Name',
      initial: tags[id] ?? '',
      action: 'Save',
    );
    if (value != null && mounted)
      await refresh((db) => db.saveTag(id, value, parent: parent));
  }

  Widget forecastList() {
    final groups = <String, List<InboxTask>>{};
    for (final task in tasks) {
      (groups[task.forecastGroup!] ??= []).add(task);
    }
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous week',
              icon: const Icon(Icons.chevron_left),
              onPressed: busy || forecastWeek == 0
                  ? null
                  : () => refresh((_) async {
                      forecastWeek--;
                    }),
            ),
            Text(forecastWeek == 0 ? 'Next seven days' : 'Week +$forecastWeek'),
            IconButton(
              tooltip: 'Next week',
              icon: const Icon(Icons.chevron_right),
              onPressed: busy
                  ? null
                  : () => refresh((_) async {
                      forecastWeek++;
                    }),
            ),
          ],
        ),
        Expanded(
          child: ListView(
            children: [
              if (groups.isEmpty) const Text('No scheduled tasks this week'),
              for (final group in groups.entries) ...[
                Text(group.key, style: Theme.of(context).textTheme.titleMedium),
                for (final task in group.value)
                  planningRow(
                    task,
                    [
                      if (task.forecastLabel!.contains('Due'))
                        'Due ${task.due}',
                      if (task.forecastLabel!.contains('Deferred'))
                        'Deferred ${task.deferred}',
                      if (task.reason == 'sequence')
                        'Blocked by ${task.blocker ?? "sequence"}',
                      if (task.reason == 'inactive')
                        'Inactive parent or project',
                      if (task.reason == 'deferred' && task.deferred == null)
                        'Deferred by parent or project',
                      if (task.hasActiveChildren) 'Finish subtasks first',
                    ].join(' · '),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget historyList() {
    final matching = history
        .where((row) => historyFilter == 'All' || row.status == historyFilter)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          children: [
            for (final status in ['All', 'Completed', 'Dropped'])
              ChoiceChip(
                label: Text(status),
                selected: historyFilter == status,
                onSelected: (_) => setState(() => historyFilter = status),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Expanded(
          child: matching.isEmpty
              ? const Center(child: Text('No tasks in this history view'))
              : ListView.builder(
                  itemCount: matching.length,
                  itemBuilder: (context, index) {
                    final row = matching[index];
                    return ListTile(
                      key: ValueKey(row.id),
                      leading: Icon(
                        row.status == 'Completed'
                            ? Icons.check_circle_outline
                            : Icons.remove_circle_outline,
                      ),
                      title: Text(row.name),
                      trailing: IconButton(
                        tooltip: 'Delete ${row.name}',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: busy
                            ? null
                            : () => deleteTask(row.id, row.name),
                      ),
                      subtitle: Text(
                        '${row.project} · ${row.status}\nLast modified ${row.modifiedLocal}',
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> selectReview(ProjectReview review) async {
    if (busy ||
        review.projectId == reviewProjectId ||
        !await allowDiscard() ||
        !mounted) {
      return;
    }
    await refresh((_) async {
      reviewProjectId = review.projectId;
      tasks = [];
      draft = null;
      projectDraft = null;
      selectedRow = null;
      selectedTaskId = null;
    });
  }

  Future<void> changeReviewInterval(ProjectReview review) async {
    final text = await askName(
      'Review interval',
      'Days (1–3650)',
      initial: review.days.toString(),
      action: 'Save',
    );
    if (!mounted || text == null) return;
    final days = int.tryParse(text);
    if (days == null || days < 1 || days > 3650) {
      setState(
        () => error = 'Enter a review interval between 1 and 3650 days.',
      );
      return;
    }
    await refresh((db) => db.review(review.projectId, days, mark: false));
  }

  Future<void> markReviewed(ProjectReview review, ProjectReview? next) async {
    if (busy || !await allowDiscard() || !mounted) return;
    await refresh((db) async {
      await db.review(review.projectId, review.days, mark: true);
      reviewProjectId = next?.projectId;
      draft = null;
      projectDraft = null;
      selectedRow = null;
      selectedTaskId = null;
    });
  }

  Widget reviewHeader(ProjectReview review) {
    final due = dueReviews;
    final index = due.indexOf(review);
    final previous = index > 0 ? due[index - 1] : null;
    final next = index >= 0 && index + 1 < due.length ? due[index + 1] : null;
    final afterMark = next ?? (due.length > 1 ? due.first : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          review.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              review.due
                  ? 'Project ${index + 1} of ${due.length}'
                  : 'Next review ${review.next}',
            ),
            TextButton(
              onPressed: busy ? null : () => changeReviewInterval(review),
              child: Text(
                'Every ${review.days} ${review.days == 1 ? "day" : "days"}',
              ),
            ),
            Text(
              review.last == null
                  ? 'Never reviewed'
                  : 'Last reviewed ${review.last}',
            ),
          ],
        ),
        Wrap(
          spacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: 'Previous project',
              onPressed: busy || previous == null
                  ? null
                  : () => selectReview(previous),
              icon: const Icon(Icons.chevron_left),
            ),
            IconButton(
              tooltip: 'Next project',
              onPressed: busy || next == null ? null : () => selectReview(next),
              icon: const Icon(Icons.chevron_right),
            ),
            FilledButton(
              onPressed: busy ? null : () => markReviewed(review, afterMark),
              child: const Text('Mark Reviewed'),
            ),
          ],
        ),
      ],
    );
  }

  Widget planningList() {
    if (view == 'History') return historyList();
    if (view == 'Search')
      return Column(
        children: [
          TextField(
            controller: searchText,
            focusNode: searchFocus,
            readOnly: hasUnsavedChanges,
            decoration: const InputDecoration(
              labelText: 'Search task names',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (_) {
              setState(() => tasks = []);
              if (busy) {
                searchPending = true;
              } else {
                refresh();
              }
            },
          ),
          const SizedBox(height: 12),
          Expanded(
            child: searchText.text.trim().isEmpty
                ? const Center(child: Text('Enter a task name'))
                : groupedTasks(tasks),
          ),
        ],
      );
    if (view == 'Forecast') return forecastList();
    if (view == 'Tags') {
      final byTag = <int?, List<InboxTask>>{};
      for (final task in tasks) {
        if (task.tags.isEmpty) (byTag[null] ??= []).add(task);
        for (final id in task.tags) (byTag[id] ??= []).add(task);
      }
      final sections = tagFilter == null && !untaggedOnly
          ? [...tags.keys, null]
          : [tagFilter];
      final projectNames = {
        for (final project in projects) project.id: project.name,
      };
      return ListView(
        children: [
          for (final id in sections)
            if (byTag.containsKey(id)) ...[
              Text(
                tags[id] ?? 'Untagged',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (final task in byTag[id]!)
                planningRow(task, projectNames[task.project], 'tag-$id'),
            ],
          if (!sections.any(byTag.containsKey)) const Text('No matching tasks'),
        ],
      );
    }
    if (view == 'Flagged') return groupedTasks(tasks);
    final visible = tasks.where(
      (task) => tagFilter == null || task.tags.contains(tagFilter),
    );
    return ListView(
      children: [
        Wrap(
          spacing: 8,
          children: [
            DropdownButton<int>(
              value: tagFilter,
              hint: const Text('All tags'),
              items: [
                const DropdownMenuItem<int>(
                  value: null,
                  child: Text('All tags'),
                ),
                for (final t in tags.entries)
                  DropdownMenuItem(value: t.key, child: Text(t.value)),
              ],
              onChanged: (value) => setState(() {
                tagFilter = value;
                untaggedOnly = false;
              }),
            ),
          ],
        ),
        ...groupedRows(visible),
      ],
    );
  }

  Widget groupedTasks(Iterable<InboxTask> visible) =>
      ListView(children: groupedRows(visible));

  List<Widget> groupedRows(Iterable<InboxTask> visible) {
    final groups = <int, List<InboxTask>>{for (final p in projects) p.id: []};
    for (final task in visible) (groups[task.project] ??= []).add(task);
    return [
      for (final group in groups.values)
        if (group.isNotEmpty) ...[
          Text(
            group.first.projectName,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          for (final task in group)
            planningRow(task, switch (task.reason) {
              'sequence' => 'Blocked by ${task.blocker ?? 'sequence'}',
              'deferred' =>
                task.deferred == null
                    ? 'Deferred by parent or project'
                    : 'Deferred ${task.deferred}',
              'inactive' => 'Inactive parent or project',
              _ => null,
            }),
        ],
      if (visible.isEmpty) const Text('No matching tasks'),
    ];
  }

  Widget flagButton(InboxTask task) => IconButton(
    tooltip: '${task.flagged ? "Unflag" : "Flag"} ${task.name}',
    icon: Icon(task.flagged ? Icons.flag : Icons.outlined_flag, size: 20),
    color: task.flagged ? const Color(0xffa36012) : null,
    onPressed: busy || hasUnsavedChanges
        ? null
        : () => refresh((db) => db.setFlag(task, !task.flagged)),
  );

  Widget planningRow(InboxTask task, [String? detail, String? group]) {
    final menu = PopupMenuButton<String>(
      tooltip: 'Actions for ${task.name}',
      enabled: !busy,
      onSelected: (action) {
        if (action == 'details') {
          selectTask(task);
        } else {
          deleteTask(task.id, task.name);
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'details', child: Text('Task details')),
        PopupMenuItem(value: 'delete', child: Text('Delete task…')),
      ],
    );
    return RowMenu(
      menu: menu,
      child: inspectable(
        task,
        '$view/${group ?? detail}/${task.id}',
        ListTile(
          title: taskTitle(task),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [flagButton(task), menu],
          ),
          subtitle: detail == null ? null : Text(detail),
          onTap: () => selectTask(task),
          leading: IconButton(
            icon: const Icon(Icons.radio_button_unchecked),
            tooltip: 'Complete task',
            onPressed: busy || hasUnsavedChanges || task.hasActiveChildren
                ? null
                : () => refresh((db) => db.complete(task.id)),
          ),
        ),
      ),
    );
  }

  Widget undoButton() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'Undo',
        onPressed: !busy && canUndo ? undo : null,
        icon: const Icon(Icons.undo),
      ),
      IconButton(
        tooltip: 'Redo',
        icon: const Icon(Icons.redo),
        onPressed: !busy && canRedo ? () => undo(redo: true) : null,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: _buildWorkspace);

  Widget _buildWorkspace(BuildContext context, BoxConstraints constraints) {
    final width =
        math.min(MediaQuery.sizeOf(context).width, constraints.maxWidth) -
        MediaQuery.paddingOf(context).horizontal;
    final compact = width < 620;
    final editing = draft;
    final editingProject = projectDraft;
    final inspectorOnly =
        (editing != null || editingProject != null) && width < 1000;
    final Widget? inspector = editingProject != null
        ? ProjectInspector(
            key: ObjectKey(editingProject),
            onDraftChanged: () => setState(() => error = null),
            onComplete: completeProject,
            draft: editingProject,
            store: store!,
            busy: busy,
            error: error,
            onChanged: (value) => setState(() {
              editingProject.settings = value;
              error = null;
            }),
            onSave: saveProjectSettings,
            onClose: closeInspector,
            undoButton: inspectorOnly ? undoButton() : null,
          )
        : editing == null
        ? null
        : TaskInspector(
            key: ObjectKey(editing),
            draft: editing,
            tags: tags,
            store: store!,
            busy: busy,
            error: error,
            onChanged: () => setState(() => error = null),
            onSave: saveTask,
            onClose: closeInspector,
            undoButton: inspectorOnly ? undoButton() : null,
          );
    final maxSidebarWidth =
        (width -
                PerspectiveRail.width -
                (inspector == null ? 0 : _inspectorWidth + 1) -
                SidebarDivider.width -
                _minTaskPaneWidth)
            .clamp(_minSidebarWidth, _maxSidebarWidth);
    final rows = outline();
    final project = outlineProject;
    final review = reviews
        .where((r) => r.projectId == reviewProjectId)
        .firstOrNull;
    final showOutline = view == null || view == 'Projects' || view == 'Review';
    final isInbox = view == null;
    return Scaffold(
      drawer: compact
          ? Drawer(
              width: hasListPane ? 300 : PerspectiveRail.width,
              child: Builder(
                builder: (ctx) => SafeArea(
                  child: Row(
                    children: [
                      perspectiveRail(ctx, drawer: true),
                      if (hasListPane)
                        Expanded(child: listPane(ctx, drawer: true)),
                    ],
                  ),
                ),
              ),
            )
          : null,
      body: FocusScope(
        autofocus: true,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.keyI &&
              HardwareKeyboard.instance.isMetaPressed &&
              !HardwareKeyboard.instance.isShiftPressed &&
              !HardwareKeyboard.instance.isAltPressed &&
              !HardwareKeyboard.instance.isControlPressed) {
            toggleDetails();
            return KeyEventResult.handled;
          }
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.keyN &&
              HardwareKeyboard.instance.isMetaPressed &&
              !HardwareKeyboard.instance.isShiftPressed &&
              !HardwareKeyboard.instance.isAltPressed &&
              !HardwareKeyboard.instance.isControlPressed) {
            quickEntry();
            return KeyEventResult.handled;
          }
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.keyF &&
              HardwareKeyboard.instance.isMetaPressed &&
              !HardwareKeyboard.instance.isShiftPressed &&
              !HardwareKeyboard.instance.isAltPressed &&
              !HardwareKeyboard.instance.isControlPressed) {
            selectView('Search');
            return KeyEventResult.handled;
          }
          if (event is! KeyDownEvent ||
              event.logicalKey != LogicalKeyboardKey.keyZ ||
              !HardwareKeyboard.instance.isMetaPressed ||
              HardwareKeyboard.instance.isAltPressed ||
              HardwareKeyboard.instance.isControlPressed) {
            return KeyEventResult.ignored;
          }
          final focused = FocusManager.instance.primaryFocus?.context;
          if (focused?.widget is EditableText ||
              focused?.findAncestorWidgetOfExactType<EditableText>() != null)
            return KeyEventResult.ignored;
          final redo = HardwareKeyboard.instance.isShiftPressed;
          if ((redo ? canRedo : canUndo) && !busy) {
            undo(redo: redo);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: SafeArea(
          child: inspectorOnly
              ? inspector!
              : Row(
                  children: [
                    if (!compact) perspectiveRail(context, drawer: false),
                    if (!compact && hasListPane) ...[
                      SizedBox(
                        width: sidebarWidth.clamp(
                          _minSidebarWidth,
                          maxSidebarWidth,
                        ),
                        child: listPane(context, drawer: false),
                      ),
                      SidebarDivider(
                        onResize: (delta) => setState(() {
                          final current = sidebarWidth.clamp(
                            _minSidebarWidth,
                            maxSidebarWidth,
                          );
                          sidebarWidth = (current + delta).clamp(
                            _minSidebarWidth,
                            maxSidebarWidth,
                          );
                        }),
                      ),
                    ],
                    Expanded(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 920),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: compact ? 18 : 30,
                              vertical: 26,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    if (compact)
                                      Builder(
                                        builder: (ctx) => IconButton(
                                          tooltip: 'Navigation',
                                          onPressed: () =>
                                              Scaffold.of(ctx).openDrawer(),
                                          icon: const Icon(Icons.menu),
                                        ),
                                      ),
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: colors.primaryContainer,
                                        borderRadius: BorderRadius.circular(13),
                                      ),
                                      child:
                                          view == 'Projects' && project != null
                                          ? ProjectOrderIcon(
                                              project.completion.approach,
                                              size: 24,
                                              color: colors.primary,
                                            )
                                          : Icon(switch (view) {
                                              'Available' => Icons.task_alt,
                                              'Projects' =>
                                                Icons.account_tree_outlined,
                                              'Tags' => Icons.sell_outlined,
                                              'Forecast' =>
                                                Icons.calendar_month_outlined,
                                              'Flagged' => Icons.outlined_flag,
                                              'Search' => Icons.search,
                                              'History' => Icons.history,
                                              'Review' =>
                                                Icons.fact_check_outlined,
                                              _ => Icons.inbox_outlined,
                                            }, color: colors.primary),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        view == 'Projects' && project != null
                                            ? project.name
                                            : view ?? Project.inbox.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: 'Georgia',
                                          fontSize: 32,
                                          color: colors.onSurface,
                                        ),
                                      ),
                                    ),
                                    if (!isInbox && project != null)
                                      IconButton(
                                        tooltip: 'Project settings',
                                        focusNode: projectSettingsFocus,
                                        onPressed: busy
                                            ? null
                                            : openProjectInspector,
                                        icon: const Icon(Icons.tune),
                                      ),

                                    undoButton(),
                                  ],
                                ),
                                const SizedBox(height: 26),
                                if (view == 'Review' && review != null)
                                  reviewHeader(review),
                                if ((view == null || view == 'Projects') &&
                                    project != null)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colors.surfaceContainerLow,
                                      border: Border.all(
                                        color: colors.outlineVariant,
                                      ),
                                      borderRadius: BorderRadius.circular(13),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: CaptureField(
                                            draft: captureDraft,
                                            projects: projects,
                                            tags: tags,
                                            enabled: !busy && store != null,
                                            decoration: const InputDecoration(
                                              hintText: 'New task',
                                              helperText: null,
                                              border: InputBorder.none,
                                              contentPadding:
                                                  EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                  ),
                                            ),
                                            onChanged: () => setState(() {}),
                                            onSubmit: capture,
                                          ),
                                        ),
                                        FilledButton(
                                          style: FilledButton.styleFrom(
                                            backgroundColor: colors.primary,
                                          ),
                                          onPressed: busy || store == null
                                              ? null
                                              : capture,
                                          child: const Text('Add'),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (error != null && inspector == null)
                                  ListTile(
                                    title: Text(error!),
                                    trailing: TextButton(
                                      onPressed: () => refresh(),
                                      child: const Text('Retry'),
                                    ),
                                  ),
                                const SizedBox(height: 22),
                                if ((view == null || view == 'Projects') &&
                                    project != null)
                                  Text(
                                    'Active tasks · ${tasks.where((task) => task.active).length}',
                                    style: TextStyle(
                                      color: colors.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                Divider(color: colors.outlineVariant),
                                if (busy)
                                  const LinearProgressIndicator(minHeight: 2),
                                if (!showOutline)
                                  Expanded(child: planningList())
                                else if (project == null && !busy)
                                  Expanded(
                                    child: Center(
                                      child: Text(
                                        view == 'Review'
                                            ? 'No projects due for review'
                                            : 'Create a project to get started',
                                      ),
                                    ),
                                  )
                                else if (tasks.isEmpty &&
                                    !busy &&
                                    error == null)
                                  Expanded(
                                    child: Center(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.task_alt_rounded,
                                            size: 34,
                                            color: Color(0xff729981),
                                          ),
                                          const SizedBox(height: 12),
                                          Text(
                                            isInbox
                                                ? 'Inbox is clear'
                                                : 'No active tasks',
                                            style: TextStyle(
                                              color: colors.primary,
                                              fontFamily: 'Georgia',
                                              fontSize: 21,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                else
                                  Expanded(
                                    child: ReorderableListView.builder(
                                      buildDefaultDragHandles: false,
                                      itemCount: rows.length,
                                      onReorderItem: (from, to) =>
                                          reorderOutline(rows, from, to),
                                      itemBuilder: (_, i) => taskRow(
                                        i,
                                        rows[i].task,
                                        rows[i].depth,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (inspector != null) ...[
                      const VerticalDivider(width: 1),
                      SizedBox(width: _inspectorWidth, child: inspector),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}
