import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show AppExitResponse;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'entry_capitalization.dart';
import 'documents.dart';
import 'inbox_store.dart';
import 'project_order_icon.dart';
import 'row_menu.dart';
import 'quick_entry.dart';
import 'capture_field.dart';
import 'completion_inspector.dart';
import 'task_inspector.dart';
import 'inline_task_name.dart';
import 'workspace_sidebar.dart';
import 'settings.dart';
import 'reminders.dart';
import 'planner_dates.dart';
import 'notes.dart';
import 'forecast_agenda.dart';
import 'screen_heading.dart';
import 'sync_controller.dart';
import 'sync_dialog.dart';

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
  AppPreferences preferences = const AppPreferences();

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'TheFlow',
    debugShowCheckedModeBanner: false,
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: settingsLocales.keys.map(settingsLocale),
    locale: settingsLocales.containsKey(preferences.locale)
        ? settingsLocale(preferences.locale!)
        : null,
    localeListResolutionCallback: (preferred, _) => preferred
        ?.where(GlobalMaterialLocalizations.delegate.isSupported)
        .firstOrNull,
    builder: (context, child) {
      final media = MediaQuery.of(context);
      return MediaQuery(
        data: media.copyWith(
          textScaler: AppTextScaler(media.textScaler, preferences.textSize),
        ),
        child: child!,
      );
    },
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
      onPreferences: (value) => setState(() => preferences = value),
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
const _minInspectorWidth = 320.0;
const _minSidebarWidth = 180.0;
const _maxSidebarWidth = 420.0;
const _minTaskPaneWidth = 400.0;

class Inbox extends StatefulWidget {
  const Inbox({
    super.key,
    required this.openStore,
    this.onAppearance,
    this.onPreferences,
  });
  final ValueChanged<ThemeMode>? onAppearance;
  final ValueChanged<AppPreferences>? onPreferences;
  final Future<InboxStore> Function() openStore;

  @override
  State<Inbox> createState() => _InboxState();
}

class _InboxState extends State<Inbox> {
  double railWidth = PerspectiveRail.width;
  double sidebarWidth = 216;
  double detailsWidth = 360;
  bool sidebarHidden = false;
  bool get tablet =>
      Theme.of(context).platform == TargetPlatform.iOS &&
      MediaQuery.sizeOf(context).shortestSide >= 600;
  final inspectorKey = GlobalKey();
  ThemeMode appearance = ThemeMode.system;
  AppPreferences preferences = const AppPreferences();
  bool settingsLoaded = false;
  SyncController? syncController;
  late final reminders = ReminderScheduler(() {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not update notifications. Retrying in a minute.',
          ),
        ),
      );
    }
  });
  bool externalRefreshPending = false;
  bool nativeToolbar = false;
  static const windowToolbar = MethodChannel('theflow/window_toolbar');
  ({bool enabled, bool open})? lastDetailsState;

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
      case 'toggleDetails':
        await toggleDetails();
      case 'settings':
        await openSettings();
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
  int calendarRevision = 0;
  List<HistoryTask> history = [];
  String historyFilter = 'All';
  final searchText = TextEditingController();
  final searchFocus = FocusNode();
  bool searchPending = false;
  Timer? clock;
  Timer? deferralClock;
  final captureDraft = CaptureDraft();
  final captureFocus = FocusNode();
  InboxStore? store;
  final hideBlockedIn = <String?>{};
  List<InboxTask> _tasks = [];
  List<InboxTask> _unblocked = [];
  List<InboxTask> get tasks => _tasks;
  set tasks(List<InboxTask> value) {
    _tasks = value;
    _unblocked = value.where((task) => task.reason != 'sequence').toList();
  }

  List<InboxTask> get visibleTasks =>
      hideBlockedIn.contains(view) ? _unblocked : tasks;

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
  Timer? inspectorSaveTimer;
  Future<void>? inspectorWrite;
  final collapsed = <String>{};

  bool get hasUnsavedChanges =>
      draft?.dirty == true || projectDraft?.dirty == true;

  // Remember the Projects pane independently of the item being edited.
  bool projectsDetailsVisible = false;

  bool canSplitDetails(double width) => tablet
      ? width >= _minTaskPaneWidth + _minInspectorWidth + SidebarDivider.width
      : width >= 1000;

  bool get inspectorOpen => draft != null || projectDraft != null;

  InboxTask? get selectedTask => rowKeys[selectedRow]?.currentContext == null
      ? null
      : tasks
            .where((task) => task.id == selectedTaskId && task.active)
            .firstOrNull;

  Future<void> updateToolbarDetails() async {
    if (!mounted || !nativeToolbar) return;
    final project = outlineProject;
    final state = (
      enabled:
          !busy &&
          (inspectorOpen ||
              selectedTask != null ||
              (project != null && project.id != Project.inbox.id)),
      open: inspectorOpen,
    );
    if (state == lastDetailsState) return;
    lastDetailsState = state;
    try {
      await windowToolbar.invokeMethod<void>('setDetailsState', {
        'enabled': state.enabled,
        'open': state.open,
      });
    } on MissingPluginException {
      // Older window runners have no Details control.
    }
  }

  List<({InboxTask task, int depth})> outline({bool includeCollapsed = false}) {
    final children = <int?, List<InboxTask>>{};
    for (final task in includeCollapsed ? tasks : visibleTasks) {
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
    onStateChange: (state) =>
        syncController?.setActive(state == AppLifecycleState.resumed),
    onResume: () {
      if (!hasUnsavedChanges) refresh();
    },
    onExitRequested: () async => await finishInspectorEdits()
        ? AppExitResponse.exit
        : AppExitResponse.cancel,
  );
  bool canUndo = false;
  bool canRedo = false;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    windowToolbar.setMethodCallHandler(handleToolbar);
    InboxStore.watchInbox.setMethodCallHandler((call) async {
      if (call.method != 'received') throw MissingPluginException();
      if (busy) {
        externalRefreshPending = true;
      } else {
        unawaited(refresh());
      }
    });
    lifecycle;
    refresh();
  }

  @override
  void dispose() {
    windowToolbar.setMethodCallHandler(null);
    InboxStore.watchInbox.setMethodCallHandler(null);
    clock?.cancel();
    deferralClock?.cancel();
    inspectorSaveTimer?.cancel();
    lifecycle.dispose();
    reminders.dispose();
    syncController?.dispose();
    searchText.dispose();
    searchFocus.dispose();
    projectSettingsFocus.dispose();
    captureFocus.dispose();
    captureDraft.text.dispose();
    super.dispose();
  }

  Future<void> refresh([
    Future<void> Function(InboxStore)? action,
    Object? savedInspector,
  ]) async {
    if (busy) return;
    var changed = false;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final db = store ??= await widget.openStore();
      if (!mounted) return;
      if (!settingsLoaded) {
        final stored = ThemeMode.values.byName(await db.appearance());
        final storedPreferences = await db.preferences();
        if (!mounted) return;
        appearance = stored;
        preferences = storedPreferences;
        settingsLoaded = true;
        widget.onAppearance?.call(stored);
        widget.onPreferences?.call(preferences);
        await configureToolbar();
      }
      if (syncController == null) {
        final controller = SyncController(
          db,
          canSync: () =>
              mounted &&
              !busy &&
              !hasUnsavedChanges &&
              ModalRoute.of(context)?.isCurrent == true,
          onChanges: () {
            if (!mounted) return;
            if (busy) {
              externalRefreshPending = true;
            } else {
              unawaited(refresh());
            }
          },
        );
        syncController = controller;
        final state = WidgetsBinding.instance.lifecycleState;
        controller.setActive(
          state == null || state == AppLifecycleState.resumed,
        );
        unawaited(controller.initialize());
      }
      if (action != null) {
        await action(db);
        changed = true;
      }
      try {
        if (await db.receiveWatchCaptures()) changed = true;
      } catch (_) {
        if (mounted) setState(() => error = 'Could not import Watch tasks.');
      }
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
          agenda: value == 'Forecast',
          query: query,
        ),
      };
      final redoAvailable = await db.canRedo();
      final undoAvailable = await db.canUndo();
      if (mounted) {
        setState(() {
          final current = draft;
          if (current != null &&
              (!current.dirty || current == savedInspector)) {
            final task = updated
                .where((t) => t.id == current.task.id)
                .firstOrNull;
            draft = task == null
                ? null
                : TaskDraft(
                    task,
                    fieldSession: current == savedInspector
                        ? current.fieldSession
                        : null,
                  );
          }
          final settings = projectDraft;
          if (settings != null &&
              (!settings.dirty || settings == savedInspector)) {
            projectDraft = outline != null && outline.id == settings.project.id
                ? ProjectDraft(
                    outline,
                    fieldSession: settings == savedInspector
                        ? settings.fieldSession
                        : null,
                  )
                : null;
          }
          // A move, completion, or project change can remove the inspected task.
          // Fall back to the current project without opening a full-screen editor.
          if (view == 'Projects' &&
              projectsDetailsVisible &&
              !inspectorOpen &&
              project != null &&
              canSplitDetails(
                MediaQuery.sizeOf(context).width -
                    MediaQuery.paddingOf(context).horizontal,
              )) {
            projectDraft = ProjectDraft(project);
            selectedRow = null;
            selectedTaskId = null;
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
        unawaited(reminders.refresh(db));
        scheduleDeferralRefresh();
      }
    } catch (e) {
      if (mounted)
        setState(() => error = e is StateError ? e.message : e.toString());
    } finally {
      if (mounted) {
        setState(() => busy = false);
        if (changed) syncController?.localEdit();
        final refreshAgain =
            externalRefreshPending || (searchPending && view == 'Search');
        externalRefreshPending = false;
        searchPending = false;
        if (refreshAgain) await refresh();
      }
    }
  }

  void scheduleDeferralRefresh() {
    deferralClock?.cancel();
    final now = DateTime.now();
    DateTime? next;
    for (final task in tasks) {
      final until = task.deferredUntil;
      if (task.active &&
          until != null &&
          until.isAfter(now) &&
          (next == null || until.isBefore(next))) {
        next = until;
      }
    }
    if (next == null) return;
    deferralClock = Timer(next.difference(now), () {
      if (!mounted) return;
      if (!busy && !hasUnsavedChanges) {
        refresh();
      } else {
        setState(() {});
        scheduleDeferralRefresh();
      }
    });
  }

  Future<void> quickEntry({bool forCurrentProject = false}) async {
    if (busy || store == null || ModalRoute.of(context)?.isCurrent != true)
      return;
    final initialDraft = forCurrentProject ? captureDraft : null;
    final initialProject = forCurrentProject ? outlineProject?.id : null;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => QuickEntry(
        store: store!,
        projects: projects,
        tags: tags,
        initialDraft: initialDraft,
        defaultProject: initialProject,
      ),
    );
    if (mounted && saved == true) {
      await refresh((_) async => initialDraft?.clear());
    }
  }

  Future<void> capture({bool continueEntry = false}) async {
    final text = captureDraft.text.text.trim();
    final project = outlineProject;
    if (text.isEmpty || project == null) return;
    var saved = false;
    await refresh((db) async {
      await captureDraft.save(db, projects, tags, project.id);
      saved = true;
      if (mounted) captureDraft.clear();
    });
    if (mounted && saved && continueEntry) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            outlineProject?.id == project.id &&
            ModalRoute.of(context)?.isCurrent == true &&
            captureFocus.context != null) {
          captureFocus.requestFocus();
        }
      });
    }
  }

  Future<bool> finishInspectorEdits() async {
    await inspectorWrite;
    if (!mounted) return false;
    if (!hasUnsavedChanges) return true;
    await saveInspector();
    if (!mounted) return false;
    if (!hasUnsavedChanges) return true;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Discard unsaved changes?'),
            content: Text(error ?? 'There are edits that could not be saved.'),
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

  void rememberTask(InboxTask task, String row) {
    if (busy || (selectedRow == row && selectedTaskId == task.id)) return;
    setState(() {
      selectedRow = row;
      selectedTaskId = task.id;
    });
  }

  Future<void> activateTask(InboxTask task, String row) async {
    rememberTask(task, row);
    if (!nativeToolbar || inspectorOpen) await selectTask(task);
  }

  Widget inspectable(InboxTask task, String row, Widget child) {
    if (!task.active) return child;
    final key = rowKeys.putIfAbsent(row, () => GlobalKey());

    return Focus(
      skipTraversal: true,
      onFocusChange: (focused) {
        if (focused) rememberTask(task, row);
      },
      child: Listener(
        key: key,
        onPointerDown: (_) => rememberTask(task, row),
        child: Opacity(
          opacity:
              task.reason == 'sequence' ||
                  task.deferredUntil?.isAfter(DateTime.now()) == true
              ? 0.62
              : 1,
          child: child,
        ),
      ),
    );
  }

  Future<void> toggleDetails() async {
    if (busy || ModalRoute.of(context)?.isCurrent != true) return;
    if (inspectorOpen) {
      await closeInspector();
    } else if (selectedTask case final task?) {
      await selectTask(task);
    } else {
      await openProjectInspector();
    }
  }

  Future<void> selectTask(InboxTask task) async {
    if (busy ||
        draft?.task.id == task.id ||
        !await finishInspectorEdits() ||
        !mounted)
      return;
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    setState(() {
      projectDraft = null;
      if (view == 'Projects') projectsDetailsVisible = true;
      draft = TaskDraft(task);
      error = null;
    });
  }

  Future<void> closeInspector() async {
    if (busy || !await finishInspectorEdits() || !mounted) return;
    final wasProject = projectDraft != null;
    setState(() {
      if (view == 'Projects') projectsDetailsVisible = false;
      draft = null;
      projectDraft = null;
      error = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final row = rowKeys[selectedRow]?.currentContext;
      if (wasProject && !nativeToolbar) {
        projectSettingsFocus.requestFocus();
      } else if (row != null) {
        Focus.of(row).requestFocus();
      }
    });
  }

  void inspectorChanged() {
    setState(() => error = null);
    scheduleInspectorSave();
  }

  void scheduleInspectorSave() {
    inspectorSaveTimer?.cancel();
    if (hasUnsavedChanges) {
      inspectorSaveTimer = Timer(
        const Duration(milliseconds: 700),
        saveInspector,
      );
    }
  }

  Future<void> saveInspector() async {
    inspectorSaveTimer?.cancel();
    if (!mounted || !hasUnsavedChanges) return;
    if (busy) {
      scheduleInspectorSave();
      return;
    }
    final task = draft;
    final project = projectDraft;
    final name = (task?.name ?? project!.name).trim();
    final invalid = name.isEmpty
        ? (task != null ? 'Enter a task name.' : 'Enter a project name.')
        : task?.repeat.fieldError ?? project?.repeat.fieldError;
    if (invalid != null) {
      setState(() => error = invalid);
      return;
    }
    final pending = refresh((db) async {
      if (task != null) {
        await db.edit(
          task.task,
          name,
          task.due,
          task.deferred,
          tags: task.tagsChanged ? task.tags : null,
          addTags: task.titleTags,
          newTags: task.newTags,
          notes: task.notesChanged ? task.notes : null,
          repeat: task.repeat.patch,
          completion: task.completion != task.task.completion
              ? task.completion
              : null,
        );
      } else {
        await db.editProject(
          project!.project,
          name,
          project.due,
          project.deferred,
          project.settings,
          repeat: project.repeat.patch,
          notes: project.notesChanged ? project.notes : null,
        );
      }
    }, task ?? project);
    inspectorWrite = pending;
    try {
      await pending;
    } finally {
      inspectorWrite = null;
    }
  }

  Future<InboxTask?> inspectorTaskAfterSaving() async {
    final id = draft?.task.id;
    if (id == null || busy || !await finishInspectorEdits() || !mounted) {
      return null;
    }
    final current = draft;
    if (current == null || current.task.id != id) return null;
    if (current.dirty) {
      setState(() => draft = TaskDraft(current.task));
    }
    return current.task;
  }

  Future<void> addInspectorTag() async {
    final task = await inspectorTaskAfterSaving();
    if (task == null || !mounted) return;
    final name = await askName(
      'Add tag',
      'Tag name',
      action: 'Add',
      capitalize: false,
    );
    if (name == null || !mounted || draft?.task.id != task.id) return;
    await refresh((db) => db.addTaskTag(task.id, name), draft);
  }

  Future<void> moveInspectorTask() async {
    final task = await inspectorTaskAfterSaving();
    if (task != null && mounted) await moveProject(task, announce: true);
  }

  Future<void> openProjectInspector() async {
    final project = outlineProject;
    if (busy ||
        project == null ||
        project.id == Project.inbox.id ||
        projectDraft != null ||
        !await finishInspectorEdits() ||
        !mounted)
      return;
    setState(() {
      draft = null;
      selectedRow = null;
      selectedTaskId = null;
      if (view == 'Projects') projectsDetailsVisible = true;
      projectDraft = ProjectDraft(project);
      error = null;
    });
  }

  Future<void> selectCurrentProjectForDetails() async {
    if (busy || (selectedTaskId == null && draft == null)) return;
    if (inspectorOpen) {
      await openProjectInspector();
    } else {
      setState(() {
        selectedRow = null;
        selectedTaskId = null;
      });
    }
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
    if (busy || !await finishInspectorEdits() || !mounted) return;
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

  Widget taskTitle(InboxTask task, String row) => task.active
      ? InlineTaskName(
          key: ValueKey(task.id),
          name: task.name,
          tags: tags,
          enabled: !busy && !hasUnsavedChanges,
          onSelect: nativeToolbar || tablet
              ? () => activateTask(task, row)
              : null,
          save: (value, tags, newTags) async {
            if (busy || hasUnsavedChanges) return false;
            await refresh(
              (db) =>
                  db.renameTask(task.id, value, tags: tags, newTags: newTags),
            );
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

  Future<void> undo({bool redo = false}) async {
    if (busy ||
        !(redo ? canRedo : canUndo) ||
        !await finishInspectorEdits() ||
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
    bool capitalize = true,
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
            textCapitalization: capitalize
                ? TextCapitalization.sentences
                : TextCapitalization.none,
            inputFormatters: capitalize ? initialCapitalization : null,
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
    if (!await finishInspectorEdits() || !mounted) return;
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

  String projectPath(int id, String name) =>
      sidebarEntries
          .where((entry) => entry.project?.id == id)
          .firstOrNull
          ?.path ??
      name;

  Future<void> moveProject(InboxTask task, {bool announce = false}) async {
    final destination = await showDialog<Project>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('Move to project'),
        children: [
          for (final p in projects.where((p) => p.id != task.project))
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, p),
              child: Text(projectPath(p.id, p.name)),
            ),
        ],
      ),
    );
    if (destination == null || !mounted) return;
    await moveTaskToProject(task, destination, announce: announce);
  }

  Future<void> moveTaskToProject(
    InboxTask task,
    Project destination, {
    bool announce = false,
  }) async {
    if (busy || hasUnsavedChanges || task.project == destination.id) return;
    await refresh((db) async {
      await db.move(task, destination.id);
      if (mounted && announce) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Moved to ${destination.name}')));
      }
    });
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
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: initialCapitalization,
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
    await nestTask(task, destination);
  }

  Future<void> nestTask(InboxTask task, InboxTask destination) async {
    if (busy ||
        hasUnsavedChanges ||
        !task.active ||
        task.project != destination.project ||
        !parentsFor(task).any((row) => row.task.id == destination.id))
      return;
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
        !await finishInspectorEdits() ||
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

  Future<void> openSettings() async {
    final db = store;
    if (busy || db == null || ModalRoute.of(context)?.isCurrent != true) return;
    final value = await showDialog<AppPreferences>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          SettingsDialog(initial: preferences, store: db, openSync: openSync),
    );
    if (!mounted || value == null) return;
    setState(() {
      preferences = value;
      calendarRevision++;
    });
    widget.onPreferences?.call(value);
    await reminders.refresh(db);
  }

  Future<void> openSync() async {
    final controller = syncController;
    if (controller == null || busy || !await finishInspectorEdits() || !mounted)
      return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SyncDialog(controller: controller),
    );
    if (mounted) await refresh();
  }

  Widget perspectiveRail(BuildContext context, {required bool drawer}) =>
      PerspectiveRail(
        view: view,
        enabled: !busy && store != null,
        nativeToolbar: nativeToolbar,
        appearance: appearance,
        onAppearance: setAppearance,
        onSettings: () {
          if (drawer) Navigator.pop(context);
          openSettings();
        },
        onQuickEntry: () {
          if (drawer) Navigator.pop(context);
          quickEntry();
        },
        onView: (value) {
          if (sidebarHidden) setState(() => sidebarHidden = false);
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

  Widget sidebar(
    BuildContext context,
    bool drawer, {
    bool inboxDestinations = false,
  }) => WorkspaceSidebar(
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
      if (busy || !await finishInspectorEdits() || !mounted) return;
      if (drawer && context.mounted) Navigator.pop(context);
      setState(() {
        selectedRow = null;
        selectedTaskId = null;
        tagFilter = id;
        untaggedOnly = untagged;
        draft = null;
      });
    },
    selectedProject: inboxDestinations ? -1 : selectedProject?.id ?? -1,
    collapsed: collapsedFolders,
    enabled: !busy && store != null,
    canOrganize: !busy && store != null && !hasUnsavedChanges,
    onSelect: (project) {
      if (drawer) Navigator.pop(context);
      if (view == 'Projects' && selectedProject?.id == project.id) {
        selectCurrentProjectForDetails();
      } else {
        selectView('Projects', project: project);
      }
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
    inboxDestinations: inboxDestinations,
    onDropTask: inboxDestinations || (view == 'Projects' && !drawer)
        ? moveTaskToProject
        : null,
  );

  String taskDates(
    InboxTask task, {
    bool includeDue = true,
    bool includeDeferred = true,
  }) => [
    if (includeDue && task.due != null)
      'Due ${formatPlannerDate(context, task.due!)}',
    if (includeDeferred && task.deferred != null)
      'Deferred ${formatPlannerDate(context, task.deferred!)}',
  ].join(' · ');

  Widget? taskMetadata(
    Set<int> tagIds, {
    String? detail,
    String dates = '',
    String? notes,
  }) {
    final labels = [
      for (final tag in tags.entries)
        if (tagIds.contains(tag.key)) tag.value,
    ];
    if (detail == null && dates.isEmpty && notes == null && labels.isEmpty) {
      return null;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        if (labels.isNotEmpty)
          Wrap(
            spacing: 5,
            runSpacing: 4,
            children: [
              for (final label in labels)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        if (detail != null) Text(detail),
        if (dates.isNotEmpty)
          Text(
            dates,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w400,
              color: Color.lerp(colors.onSurfaceVariant, colors.surface, 0.14),
            ),
          ),
        if (notes != null) NotePreview(notes),
      ],
    );
  }

  Widget taskListHeader(bool showCount) {
    final hidden = hideBlockedIn.contains(view);
    final blocked = tasks.length - _unblocked.length;
    if (!showCount && !hidden && blocked == 0) return const SizedBox.shrink();
    return Row(
      children: [
        Expanded(
          child: Text(
            showCount
                ? 'Active tasks · ${visibleTasks.where((task) => task.active).length}'
                : '',
            style: TextStyle(
              color: colors.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (hidden || blocked > 0)
          IconButton(
            tooltip: hidden ? 'Show blocked tasks' : 'Hide blocked tasks',
            icon: Icon(
              hidden
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 19,
            ),
            onPressed: busy
                ? null
                : () => setState(() {
                    if (hidden) {
                      hideBlockedIn.remove(view);
                    } else {
                      hideBlockedIn.add(view);
                    }
                  }),
          ),
      ],
    );
  }

  Widget taskRow(int index, InboxTask task, int depth) {
    final group = siblings(task);
    final position = group.indexOf(task);
    final hasChildren = tasks.any((other) => other.parent == task.key);
    final canChange = task.active && !busy && !hasUnsavedChanges;
    final availability = switch (task.reason) {
      'sequence' => 'Blocked by ${task.blocker}',
      'deferred' =>
        task.blocker != null
            ? 'Deferred by ${task.blocker}'
            : task.deferred == null
            ? 'Deferred by project'
            : null,
      'inactive' => task.active ? 'Inactive parent' : 'Finished group',
      _ => task.hasActiveChildren ? 'Finish subtasks first' : null,
    };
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
        if (!nativeToolbar)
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
    final tile = RowMenu(
      menu: menu,
      child: inspectable(
        task,
        task.id,
        ListTile(
          onTap: !busy && task.active
              ? () => activateTask(task, task.id)
              : null,
          selected: nativeToolbar
              ? selectedRow == task.id
              : draft?.task.id == task.id,
          subtitle: taskMetadata(
            task.tags,
            detail: availability,
            dates: taskDates(task),
            notes: task.notes,
          ),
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
          title: taskTitle(task, task.id),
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
    final feedback = Material(
      color: colors.surfaceContainerHigh,
      elevation: 4,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            task.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colors.onSurface),
          ),
        ),
      ),
    );
    final touch =
        Theme.of(context).platform == TargetPlatform.iOS ||
        Theme.of(context).platform == TargetPlatform.android;
    return DragTarget<InboxTask>(
      key: ValueKey(task.id),
      onWillAcceptWithDetails: (details) =>
          canChange &&
          details.data.project == task.project &&
          parentsFor(details.data).any((row) => row.task.id == task.id),
      onAcceptWithDetails: (details) => nestTask(details.data, task),
      builder: (context, candidates, _) {
        final highlight = candidates.isNotEmpty;
        final target = DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: highlight
                ? Border.all(color: colors.primary, width: 2)
                : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: tile,
        );
        // Preserve horizontal filing gestures and vertical scrolling on touch.
        return Draggable<InboxTask>(
          data: task,
          maxSimultaneousDrags: canChange ? 1 : 0,
          affinity: touch ? Axis.horizontal : null,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: feedback,
          child: touch
              ? LongPressDraggable<InboxTask>(
                  data: task,
                  delay: const Duration(milliseconds: 350),
                  maxSimultaneousDrags: canChange ? 1 : 0,
                  dragAnchorStrategy: pointerDragAnchorStrategy,
                  feedback: feedback,
                  child: target,
                )
              : target,
        );
      },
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
      capitalize: false,
      initial: tags[id] ?? '',
      action: 'Save',
    );
    if (value != null && mounted)
      await refresh((db) => db.saveTag(id, value, parent: parent));
  }

  Widget forecastList() => ForecastAgenda(
    tasks: visibleTasks,
    calendarRevision: calendarRevision,
    taskRow: (task) => planningRow(
      task,
      group: '${task.forecastGroup}/${task.forecastLabel}',
      dates: taskDates(
        task,
        includeDue: task.forecastLabel!.contains('Due'),
        includeDeferred: task.forecastLabel!.contains('Deferred'),
      ),
      detail: [
        if (task.reason == 'sequence')
          'Blocked by ${task.blocker ?? "sequence"}',
        if (task.reason == 'inactive') 'Inactive parent or project',
        if (task.reason == 'deferred' && task.deferred == null)
          'Deferred by parent or project',
        if (task.hasActiveChildren) 'Finish subtasks first',
      ].join(' · '),
    ),
  );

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
                      onTap: documentsSupported && !busy
                          ? () => showDocuments(context, store!, taskId: row.id)
                          : null,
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
                      subtitle: taskMetadata(
                        row.tags,
                        detail: '${row.project} · ${row.status}',
                        dates:
                            'Last modified ${formatPlannerDate(context, row.modifiedLocal)}',
                        notes: row.notes,
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> selectReview(ProjectReview review) async {
    if (review.projectId == reviewProjectId) {
      await selectCurrentProjectForDetails();
      return;
    }
    if (busy || !await finishInspectorEdits() || !mounted) {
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
      capitalize: false,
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
    if (busy || !await finishInspectorEdits() || !mounted) return;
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
        ResponsiveHeading(
          review.name,
          style: Theme.of(context).textTheme.titleLarge!,
          maxLines: 3,
        ),
        Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              review.due
                  ? 'Project ${index + 1} of ${due.length}'
                  : 'Next review ${formatPlannerDate(context, review.next)}',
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
                  : 'Last reviewed ${formatPlannerDate(context, review.last!)}',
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
    final tasks = visibleTasks;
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
              setState(() => this.tasks = []);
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
                planningRow(
                  task,
                  detail: projectNames[task.project],
                  group: 'tag-$id',
                ),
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
            planningRow(
              task,
              detail: switch (task.reason) {
                'sequence' => 'Blocked by ${task.blocker ?? 'sequence'}',
                'deferred' when task.deferred == null =>
                  'Deferred by parent or project',
                'inactive' => 'Inactive parent or project',
                _ => null,
              },
              dates: task.reason == 'deferred'
                  ? taskDates(task, includeDue: false)
                  : '',
            ),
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

  Widget planningRow(
    InboxTask task, {
    String? detail,
    String? group,
    String dates = '',
  }) {
    final row = '$view/${group ?? detail}/${task.id}';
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
      itemBuilder: (_) => [
        if (!nativeToolbar)
          const PopupMenuItem(value: 'details', child: Text('Task details')),
        const PopupMenuItem(value: 'delete', child: Text('Delete task…')),
      ],
    );
    return RowMenu(
      menu: menu,
      child: inspectable(
        task,
        row,
        ListTile(
          title: taskTitle(task, row),
          selected: nativeToolbar
              ? selectedRow == row
              : draft?.task.id == task.id,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [flagButton(task), menu],
          ),
          subtitle: taskMetadata(
            task.tags,
            detail: detail?.isEmpty == true ? null : detail,
            dates: dates,
            notes: task.notes,
          ),
          onTap: busy ? null : () => activateTask(task, row),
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

  Widget workspaceHeading(
    Project? project, {
    required bool compact,
    required bool canToggleSidebar,
  }) {
    final showProject = view == 'Projects' && project != null;
    return ScreenHeading(
      title: showProject ? project.name : view ?? Project.inbox.name,
      style: TextStyle(
        fontFamily: 'Georgia',
        fontSize: 32,
        color: colors.onSurface,
      ),
      minSize: 24,
      navigation: canToggleSidebar
          ? IconButton(
              tooltip: sidebarHidden ? 'Show sidebar' : 'Hide sidebar',
              onPressed: () => setState(() => sidebarHidden = !sidebarHidden),
              icon: Icon(
                sidebarHidden ? Icons.menu_open : Icons.view_sidebar_outlined,
              ),
            )
          : compact
          ? Builder(
              builder: (context) => IconButton(
                tooltip: 'Navigation',
                onPressed: () => Scaffold.of(context).openDrawer(),
                icon: const Icon(Icons.menu),
              ),
            )
          : null,
      icon: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: colors.primaryContainer,
          borderRadius: BorderRadius.circular(13),
        ),
        child: showProject
            ? ProjectOrderIcon(
                project.completion.approach,
                size: 24,
                color: colors.primary,
              )
            : Icon(switch (view) {
                'Available' => Icons.task_alt,
                'Projects' => Icons.account_tree_outlined,
                'Tags' => Icons.sell_outlined,
                'Forecast' => Icons.calendar_month_outlined,
                'Flagged' => Icons.outlined_flag,
                'Search' => Icons.search,
                'History' => Icons.history,
                'Review' => Icons.fact_check_outlined,
                _ => Icons.inbox_outlined,
              }, color: colors.primary),
      ),
      actions: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!nativeToolbar && view != null && project != null)
            IconButton(
              tooltip: 'Project settings',
              focusNode: projectSettingsFocus,
              onPressed: busy ? null : openProjectInspector,
              icon: const Icon(Icons.tune),
            ),
          undoButton(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: _buildWorkspace);

  Widget _buildWorkspace(BuildContext context, BoxConstraints constraints) {
    if (nativeToolbar) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => updateToolbarDetails(),
      );
    }
    final width =
        math.min(MediaQuery.sizeOf(context).width, constraints.maxWidth) -
        MediaQuery.paddingOf(context).horizontal;

    // Decide which panes fit using their minimum sizes. Clamp only the
    // rendered widths so widening the window restores the preferred sizes.
    const sidebarSpace = _minSidebarWidth + SidebarDivider.width;
    final inspectorSpace = inspectorOpen
        ? _minInspectorWidth + SidebarDivider.width
        : 0.0;
    final available = width - _minTaskPaneWidth - inspectorSpace;
    final fitsSidebar = available >= PerspectiveRail.width + sidebarSpace;
    final canToggleSidebar =
        tablet && fitsSidebar && (hasListPane || view == null);
    final compact = width < 620 || (tablet && !fitsSidebar);
    final hideSidebar = canToggleSidebar && sidebarHidden;
    final showInboxProjects = view == null && fitsSidebar && !hideSidebar;
    final showSidebar =
        !compact && !hideSidebar && (hasListPane || showInboxProjects);
    final maxRail = (available - (showSidebar ? sidebarSpace : 0)).clamp(
      PerspectiveRail.width,
      156.0,
    );
    final rail = compact ? 0.0 : railWidth.clamp(76.0, maxRail);
    final maxSidebarWidth = (available - rail - SidebarDivider.width).clamp(
      _minSidebarWidth,
      _maxSidebarWidth,
    );
    final sidebarSize = showSidebar
        ? sidebarWidth.clamp(_minSidebarWidth, maxSidebarWidth)
        : 0.0;
    final maxDetails =
        (available -
                rail -
                (showSidebar ? sidebarSize + SidebarDivider.width : 0) +
                _minInspectorWidth)
            .clamp(_minInspectorWidth, 560.0);
    final details = detailsWidth.clamp(_minInspectorWidth, maxDetails);
    final tightSpacing =
        compact ||
        (tablet &&
            (inspectorOpen || MediaQuery.viewInsetsOf(context).bottom > 0));
    final editing = draft;
    final editingProject = projectDraft;
    final dateDefaults = (preferences.dueMinutes, preferences.deferredMinutes);
    final inspectorOnly = inspectorOpen && !canSplitDetails(width);
    final Widget? inspector = editingProject != null
        ? ProjectInspector(
            key: ObjectKey(editingProject.fieldSession),
            onDraftChanged: inspectorChanged,
            onComplete: completeProject,
            draft: editingProject,
            store: store!,
            dateDefaults: dateDefaults,
            busy: busy,
            error: error,
            onChanged: (value) {
              editingProject.settings = value;
              inspectorChanged();
            },
            onClose: closeInspector,
            undoButton: inspectorOnly ? undoButton() : null,
          )
        : editing == null
        ? null
        : TaskInspector(
            key: ObjectKey(editing.fieldSession),
            draft: editing,
            projectPath: projectPath(
              editing.task.project,
              editing.task.projectName,
            ),
            tags: tags,
            store: store!,
            dateDefaults: dateDefaults,
            busy: busy,
            error: error,
            onChanged: inspectorChanged,
            onAddTag: addInspectorTag,
            onMoveProject: projects.length > 1 ? moveInspectorTask : null,
            onClose: closeInspector,
            undoButton: inspectorOnly ? undoButton() : null,
          );
    final rows = outline();
    final project = outlineProject;
    final review = reviews
        .where((r) => r.projectId == reviewProjectId)
        .firstOrNull;
    final showOutline = view == null || view == 'Projects' || view == 'Review';
    final isInbox = view == null;
    final showCapture =
        !inspectorOnly && (isInbox || view == 'Projects') && project != null;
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
              (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.numpadEnter) &&
              !HardwareKeyboard.instance.isMetaPressed &&
              !HardwareKeyboard.instance.isShiftPressed &&
              !HardwareKeyboard.instance.isAltPressed &&
              !HardwareKeyboard.instance.isControlPressed &&
              showCapture &&
              !busy &&
              store != null) {
            final focused = FocusManager.instance.primaryFocus?.context;
            if (captureFocus.hasFocus ||
                (focused != null &&
                    (focused.widget is EditableText ||
                        focused.findAncestorWidgetOfExactType<EditableText>() !=
                            null ||
                        Actions.maybeFind<ActivateIntent>(
                              focused,
                            )?.isEnabled(const ActivateIntent()) ==
                            true))) {
              return KeyEventResult.ignored;
            }
            captureFocus.requestFocus();
            return KeyEventResult.handled;
          }
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.comma &&
              HardwareKeyboard.instance.isMetaPressed &&
              !HardwareKeyboard.instance.isShiftPressed &&
              !HardwareKeyboard.instance.isAltPressed &&
              !HardwareKeyboard.instance.isControlPressed) {
            openSettings();
            return KeyEventResult.handled;
          }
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
              ? KeyedSubtree(key: inspectorKey, child: inspector!)
              : Row(
                  children: [
                    if (!compact)
                      SizedBox(
                        width: rail,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            perspectiveRail(context, drawer: false),
                            Positioned(
                              top: 0,
                              bottom: 0,
                              right: 0,
                              child: SidebarDivider(
                                label: 'Resize navigation',
                                onResize: (delta) => setState(() {
                                  railWidth = (rail + delta).clamp(
                                    76.0,
                                    maxRail,
                                  );
                                }),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (showSidebar) ...[
                      SizedBox(
                        width: sidebarSize,
                        child: showInboxProjects
                            ? sidebar(context, false, inboxDestinations: true)
                            : listPane(context, drawer: false),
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
                      key: const ValueKey('task-pane'),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 920),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: tightSpacing ? 18 : 30,
                              vertical: tightSpacing ? 12 : 26,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                workspaceHeading(
                                  project,
                                  compact: compact,
                                  canToggleSidebar: canToggleSidebar,
                                ),
                                SizedBox(height: tightSpacing ? 14 : 26),
                                if (view == 'Review' && review != null)
                                  reviewHeader(review),
                                if (project?.notes case final notes?
                                    when view == 'Projects' ||
                                        view == 'Review') ...[
                                  NotePreview(notes),
                                  const SizedBox(height: 12),
                                ],
                                if (showCapture)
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
                                            focusNode: captureFocus,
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
                                            onSubmit: () => capture(
                                              continueEntry:
                                                  preferences.enterCreatesNext,
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Notes and scheduling',
                                          onPressed: busy || store == null
                                              ? null
                                              : () => quickEntry(
                                                  forCurrentProject: true,
                                                ),
                                          icon: const Icon(Icons.tune),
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
                                taskListHeader(
                                  (isInbox || view == 'Projects') &&
                                      project != null,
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
                                else if (visibleTasks.isEmpty &&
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
                                            tasks.isNotEmpty
                                                ? 'Blocked tasks hidden'
                                                : isInbox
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
                      SidebarDivider(
                        label: 'Resize details',
                        trailing: true,
                        onResize: (delta) => setState(() {
                          detailsWidth = (details - delta).clamp(
                            _minInspectorWidth,
                            maxDetails,
                          );
                        }),
                      ),
                      SizedBox(
                        width: details,
                        child: KeyedSubtree(
                          key: inspectorKey,
                          child: inspector,
                        ),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}
