import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'inbox_store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MaterialApp(
      title: 'TheFlow',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: _pine, surface: _paper),
        scaffoldBackgroundColor: _paper,
      ),
      home: Inbox(openStore: openStore),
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
const _rail = Color(0xff183a32);
const _mint = Color(0xffb5d8ba);

class Inbox extends StatefulWidget {
  const Inbox({super.key, required this.openStore});
  final Future<InboxStore> Function() openStore;

  @override
  State<Inbox> createState() => _InboxState();
}

class _InboxState extends State<Inbox> {
  final name = TextEditingController();
  InboxStore? store;
  List<InboxTask> tasks = [];
  Project selected = Project.inbox;
  List<Project> projects = [Project.inbox];
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    name.dispose();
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
      if (action != null) await action(db);
      final directory = await db.projects();
      final updated = await db.list(selected.id);
      if (mounted)
        setState(() {
          tasks = updated;
          projects = directory;
        });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void capture() {
    final text = name.text.trim();
    if (text.isEmpty) return;
    refresh((db) async {
      await db.capture(text, selected.id);
      if (mounted) name.clear();
    });
  }

  void selectProject(Project project) {
    if (busy || project.id == selected.id) return;
    refresh((_) async {
      selected = project;
      tasks = [];
      name.clear();
    });
  }

  Future<void> newProject() async {
    var draft = '';
    final title = await showDialog<String>(
      context: context,
      builder: (dialog) {
        void submit() {
          if (draft.trim().isNotEmpty) Navigator.pop(dialog, draft.trim());
        }

        return AlertDialog(
          title: const Text('New project'),
          content: TextField(
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Project name'),
            onChanged: (value) => draft = value,
            onSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(onPressed: submit, child: const Text('Create')),
          ],
        );
      },
    );
    if (title == null || !mounted) return;
    refresh((db) async {
      selected = await db.createProject(title);
      tasks = [];
      name.clear();
    });
  }

  Future<void> moveProject(InboxTask task) async {
    final destination = await showDialog<Project>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('Move to project'),
        children: [
          for (final p in projects.where((p) => p.id != selected.id))
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, p),
              child: Text(p.name),
            ),
        ],
      ),
    );
    if (destination == null || !mounted) return;
    await refresh((db) => db.move(task, destination.id));
  }

  void reorder(int from, int to) {
    if (busy || from == to) return;
    refresh((db) => db.move(tasks[from], selected.id, tasks[to].position));
  }

  Widget sidebar(BuildContext context, bool compact) {
    void closeDrawer() {
      if (compact) Navigator.pop(context);
    }

    Widget entry(Project p) {
      final active = selected.id == p.id;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: ListTile(
          dense: true,
          enabled: !busy,
          selected: active,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          selectedTileColor: const Color(0xff31564a),
          textColor: Colors.white70,
          iconColor: _mint,
          selectedColor: Colors.white,
          leading: Icon(
            p.id == 1 ? Icons.inbox_outlined : Icons.folder_outlined,
            size: 20,
          ),
          title: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis),
          onTap: () {
            closeDrawer();
            selectProject(p);
          },
        ),
      );
    }

    return Material(
      color: _rail,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 28, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 0, 32),
              child: Row(
                children: [
                  const Icon(Icons.waves_rounded, color: _mint, size: 27),
                  const SizedBox(width: 10),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'TheFlow',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.7,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            entry(Project.inbox),
            const SizedBox(height: 20),
            Row(
              children: [
                const Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: 12),
                    child: Text(
                      'Projects',
                      style: TextStyle(
                        color: _mint,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'New project',
                  iconSize: 18,
                  color: _mint,
                  onPressed: busy
                      ? null
                      : () {
                          closeDrawer();
                          newProject();
                        },
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            Expanded(
              child: ListView(children: projects.skip(1).map(entry).toList()),
            ),
          ],
        ),
      ),
    );
  }

  Widget taskRow(int index) {
    final task = tasks[index];
    return ListTile(
      key: ValueKey(task.id),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: IconButton(
        tooltip: 'Complete ${task.name}',
        color: _pine,
        onPressed: busy ? null : () => refresh((db) => db.complete(task.id)),
        icon: const Icon(Icons.radio_button_unchecked, size: 21),
      ),
      title: Text(task.name),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PopupMenuButton<String>(
            enabled: !busy,
            tooltip: 'Actions for ${task.name}',
            icon: const Icon(Icons.more_horiz, size: 21),
            onSelected: (action) {
              switch (action) {
                case 'move':
                  moveProject(task);
                case 'up':
                  reorder(index, index - 1);
                case 'down':
                  reorder(index, index + 1);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'move',
                enabled: projects.length > 1,
                child: const Text('Move to project…'),
              ),
              PopupMenuItem(
                value: 'up',
                enabled: index > 0,
                child: const Text('Move up'),
              ),
              PopupMenuItem(
                value: 'down',
                enabled: index + 1 < tasks.length,
                child: const Text('Move down'),
              ),
            ],
          ),
          ReorderableDragStartListener(
            index: index,
            enabled: !busy,
            child: const MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: Padding(
                padding: EdgeInsets.all(6),
                child: Icon(
                  Icons.drag_indicator,
                  size: 18,
                  color: Colors.black38,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 620;
    final isInbox = selected.id == 1;
    return Scaffold(
      drawer: compact
          ? Drawer(child: Builder(builder: (ctx) => sidebar(ctx, true)))
          : null,
      body: SafeArea(
        child: Row(
          children: [
            if (!compact) SizedBox(width: 216, child: sidebar(context, false)),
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
                                  tooltip: 'Projects',
                                  onPressed: () =>
                                      Scaffold.of(ctx).openDrawer(),
                                  icon: const Icon(Icons.menu),
                                ),
                              ),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xffe3ecde),
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: Icon(
                                isInbox
                                    ? Icons.inbox_outlined
                                    : Icons.folder_outlined,
                                color: _pine,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                selected.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'Georgia',
                                  fontSize: 32,
                                  color: _rail,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 26),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            border: Border.all(color: const Color(0xffd6ddd3)),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: name,
                                  enabled: !busy && store != null,
                                  decoration: const InputDecoration(
                                    hintText: 'New task',
                                    border: InputBorder.none,
                                    contentPadding: EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                  ),
                                  onSubmitted: (_) => capture(),
                                ),
                              ),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: _pine,
                                ),
                                onPressed: busy || store == null
                                    ? null
                                    : capture,
                                child: const Text('Add'),
                              ),
                            ],
                          ),
                        ),
                        if (error != null)
                          ListTile(
                            title: Text(error!),
                            trailing: TextButton(
                              onPressed: () => refresh(),
                              child: const Text('Retry'),
                            ),
                          ),
                        const SizedBox(height: 22),
                        Text(
                          'Active tasks · ${tasks.length}',
                          style: const TextStyle(
                            color: _pine,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Divider(color: Color(0xffdce1d6)),
                        if (busy) const LinearProgressIndicator(minHeight: 2),
                        if (tasks.isEmpty && !busy && error == null)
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
                                    style: const TextStyle(
                                      color: _pine,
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
                              itemCount: tasks.length,
                              onReorderItem: reorder,
                              itemBuilder: (_, i) => taskRow(i),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
