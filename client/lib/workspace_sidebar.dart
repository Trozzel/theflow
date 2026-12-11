import 'package:material_ui/material_ui.dart';

import 'inbox_store.dart';
import 'row_menu.dart';

const _background = Color(0xff183a32);
const _mint = Color(0xffb5d8ba);
const _selection = Color(0xff31564a);

enum _Action { subfolder, project, rename, folder, root, up, down }

class WorkspaceSidebar extends StatefulWidget {
  const WorkspaceSidebar({
    super.key,
    required this.entries,
    required this.tags,
    required this.selectedTag,
    required this.untaggedOnly,
    required this.onTag,
    required this.onEditTag,
    required this.onQuickEntry,
    required this.onTagAction,
    required this.onBrowseProjects,
    required this.view,
    required this.onView,
    required this.selectedProject,
    required this.collapsed,
    required this.enabled,
    required this.canOrganize,
    required this.onSelect,
    required this.onNewFolder,
    required this.onNewProject,
    required this.onRename,
    required this.onToggle,
    required this.onMove,
  });

  final List<WorkspaceTag> tags;
  final int? selectedTag;
  final bool untaggedOnly;
  final void Function(int? id, {bool untagged}) onTag;
  final ValueChanged<int?> onEditTag;
  final void Function(WorkspaceTag, String) onTagAction;
  final VoidCallback onBrowseProjects, onQuickEntry;
  final String? view;
  final ValueChanged<String> onView;
  final List<SidebarEntry> entries;
  final int selectedProject;
  final Set<int> collapsed;
  final bool enabled;
  final bool canOrganize;
  final ValueChanged<Project> onSelect;
  final ValueChanged<int?> onNewFolder;
  final ValueChanged<int?> onNewProject;
  final ValueChanged<SidebarEntry> onRename;
  final ValueChanged<int> onToggle;
  final void Function(SidebarEntry, SidebarDestination, int?) onMove;

  @override
  State<WorkspaceSidebar> createState() => _WorkspaceSidebarState();
}

class _WorkspaceSidebarState extends State<WorkspaceSidebar> {
  bool dragging = false;
  final collapsedTags = <int>{};

  Widget tagBrowser() {
    final children = <int?, List<WorkspaceTag>>{};
    for (final tag in widget.tags) (children[tag.parent] ??= []).add(tag);
    final seen = <int>{};
    Iterable<Widget> branch(int? parent, int depth) sync* {
      for (final tag in children[parent] ?? const <WorkspaceTag>[]) {
        if (!seen.add(tag.id)) continue;
        final nested = children.containsKey(tag.id);
        final closed = collapsedTags.contains(tag.id);
        final menu = PopupMenuButton<String>(
          tooltip: 'Organize ${tag.name}',
          enabled: widget.canOrganize,
          icon: const Icon(Icons.more_horiz, color: _mint, size: 16),
          onSelected: (action) => widget.onTagAction(tag, action),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'child', child: Text('New subtag…')),
            PopupMenuItem(value: 'rename', child: Text('Rename…')),
            PopupMenuItem(value: 'move', child: Text('Move tag…')),
            PopupMenuItem(value: 'delete', child: Text('Delete unused tag')),
          ],
        );
        yield RowMenu(
          menu: menu,
          child: ListTile(
            trailing: menu,
            key: ValueKey('sidebar-tag-${tag.id}'),
            dense: true,
            contentPadding: EdgeInsets.only(
              left: 8 + depth.clamp(0, 4) * 10,
              right: 4,
            ),
            minLeadingWidth: 18,
            horizontalTitleGap: 6,
            leading: nested
                ? IconButton(
                    tooltip: '${closed ? "Expand" : "Collapse"} ${tag.name}',
                    onPressed: () => setState(() {
                      if (!collapsedTags.remove(tag.id))
                        collapsedTags.add(tag.id);
                    }),
                    icon: Icon(
                      closed ? Icons.chevron_right : Icons.expand_more,
                    ),
                  )
                : const Icon(Icons.sell_outlined, size: 17),
            selected: widget.selectedTag == tag.id,
            title: Text(tag.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: widget.enabled ? () => widget.onTag(tag.id) : null,
          ),
        );
        if (!closed) yield* branch(tag.id, depth + 1);
      }
    }

    return ListTileTheme(
      textColor: Colors.white70,
      iconColor: _mint,
      selectedColor: Colors.white,
      selectedTileColor: _selection,
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Tags',
                  style: TextStyle(color: _mint, fontWeight: FontWeight.w600),
                ),
              ),
              if (widget.selectedTag != null)
                IconButton(
                  tooltip: 'Rename tag',
                  color: _mint,
                  onPressed: widget.enabled
                      ? () => widget.onEditTag(widget.selectedTag)
                      : null,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                ),
              IconButton(
                tooltip: 'New tag',
                color: _mint,
                onPressed: widget.enabled ? () => widget.onEditTag(null) : null,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          Expanded(
            child: ListView(
              children: [
                ListTile(
                  dense: true,
                  selected: widget.selectedTag == null && !widget.untaggedOnly,
                  title: const Text('All tags'),
                  onTap: widget.enabled ? () => widget.onTag(null) : null,
                ),
                ListTile(
                  key: const ValueKey('sidebar-untagged'),
                  dense: true,
                  selected: widget.untaggedOnly,
                  title: const Text('Untagged'),
                  onTap: widget.enabled
                      ? () => widget.onTag(null, untagged: true)
                      : null,
                ),
                ...branch(null, 0),
              ],
            ),
          ),
          ListTile(
            dense: true,
            leading: const Icon(Icons.checklist),
            title: const Text('Browse projects'),
            onTap: widget.enabled ? widget.onBrowseProjects : null,
          ),
        ],
      ),
    );
  }

  List<({SidebarEntry entry, int depth})> visibleRows() {
    final depths = <int?, int>{null: 0};
    final hidden = <int>{};
    final rows = <({SidebarEntry entry, int depth})>[];
    for (final entry in widget.entries) {
      final depth = depths[entry.parent]!;
      if (entry.folder case final int folder) {
        depths[folder] = depth + 1;
        if (hidden.contains(entry.parent) ||
            widget.collapsed.contains(folder)) {
          hidden.add(folder);
        }
      }
      if (!hidden.contains(entry.parent))
        rows.add((entry: entry, depth: depth));
    }
    return rows;
  }

  bool canMove(SidebarEntry source, int? folder) {
    if (!widget.canOrganize) return false;
    if (source.folder == null || folder == null) return true;
    final excluded = <int>{source.folder!};
    for (final entry in widget.entries) {
      if (entry.folder != null && excluded.contains(entry.parent))
        excluded.add(entry.folder!);
    }
    return !excluded.contains(folder);
  }

  void relative(
    SidebarEntry source,
    SidebarEntry anchor, {
    required bool after,
  }) {
    widget.onMove(
      source,
      SidebarDestination.relative(anchor.id, after: after),
      anchor.parent,
    );
  }

  Future<void> selectFolder(
    SidebarEntry source,
    List<SidebarEntry> destinations,
  ) async {
    final destination = await showDialog<SidebarEntry>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Move to folder'),
        children: [
          for (final folder in destinations)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, folder),
              child: Text(folder.path),
            ),
        ],
      ),
    );
    if (!mounted || destination == null) return;
    widget.onMove(
      source,
      SidebarDestination.inside(destination.folder),
      destination.folder,
    );
  }

  PopupMenuButton<_Action> menu(SidebarEntry entry) {
    final siblings = widget.entries
        .where((item) => item.parent == entry.parent)
        .toList();
    final index = siblings.indexOf(entry);
    final destinations = widget.entries
        .where(
          (item) =>
              item.folder != null &&
              item.folder != entry.parent &&
              canMove(entry, item.folder),
        )
        .toList();
    return PopupMenuButton<_Action>(
      tooltip: 'Organize ${entry.name}',
      padding: EdgeInsets.zero,
      icon: const Icon(Icons.more_horiz, color: _mint, size: 19),
      enabled: widget.canOrganize,
      onSelected: (action) {
        switch (action) {
          case _Action.subfolder:
            widget.onNewFolder(entry.folder);
          case _Action.project:
            widget.onNewProject(entry.folder);
          case _Action.rename:
            widget.onRename(entry);
          case _Action.folder:
            selectFolder(entry, destinations);
          case _Action.root:
            widget.onMove(entry, const SidebarDestination.inside(null), null);
          case _Action.up:
            relative(entry, siblings[index - 1], after: false);
          case _Action.down:
            relative(entry, siblings[index + 1], after: true);
        }
      },
      itemBuilder: (_) => [
        if (entry.folder != null) ...const [
          PopupMenuItem(
            value: _Action.subfolder,
            child: Text('New subfolder…'),
          ),
          PopupMenuItem(
            value: _Action.project,
            child: Text('New project here…'),
          ),
          PopupMenuItem(value: _Action.rename, child: Text('Rename…')),
          PopupMenuDivider(),
        ],
        PopupMenuItem(
          value: _Action.folder,
          enabled: destinations.isNotEmpty,
          child: const Text('Move to folder…'),
        ),
        PopupMenuItem(
          value: _Action.root,
          enabled: entry.parent != null,
          child: const Text('Move to top level'),
        ),
        PopupMenuItem(
          value: _Action.up,
          enabled: index > 0,
          child: const Text('Move up'),
        ),
        PopupMenuItem(
          value: _Action.down,
          enabled: index + 1 < siblings.length,
          child: const Text('Move down'),
        ),
      ],
    );
  }

  Widget dropLine(SidebarEntry target, {required bool after}) =>
      DragTarget<SidebarEntry>(
        key: ValueKey('sidebar-${after ? 'after' : 'before'}-${target.id}'),
        onWillAcceptWithDetails: (details) =>
            details.data.id != target.id &&
            canMove(details.data, target.parent),
        onAcceptWithDetails: (details) =>
            relative(details.data, target, after: after),
        builder: (context, candidates, rejected) => SizedBox(
          height: 6,
          child: candidates.isEmpty
              ? null
              : const Divider(height: 6, thickness: 2, color: _mint),
        ),
      );

  Widget row(SidebarEntry entry, int depth) {
    final folder = entry.folder;
    final closed = widget.collapsed.contains(folder);
    final project = entry.project;
    final indent = depth.clamp(0, 5) * 12.0;
    final actions = menu(entry);
    final tile = RowMenu(
      menu: actions,
      child: DragTarget<SidebarEntry>(
        key: ValueKey('sidebar-item-${entry.id}'),
        onWillAcceptWithDetails: (details) =>
            folder != null && canMove(details.data, folder),
        onAcceptWithDetails: (details) => widget.onMove(
          details.data,
          SidebarDestination.inside(folder),
          folder,
        ),
        builder: (context, candidates, rejected) => ListTile(
          dense: true,
          enabled: widget.enabled,
          minLeadingWidth: 20,
          horizontalTitleGap: 6,
          contentPadding: const EdgeInsets.only(left: 6),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          selected: project?.id == widget.selectedProject,
          selectedTileColor: _selection,
          tileColor: candidates.isEmpty ? null : _selection,
          selectedColor: Colors.white,
          textColor: Colors.white70,
          iconColor: _mint,
          leading: folder == null
              ? const Icon(Icons.checklist, size: 18)
              : Tooltip(
                  message: '${closed ? 'Expand' : 'Collapse'} ${entry.name}',
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        closed ? Icons.chevron_right : Icons.expand_more,
                        size: 14,
                      ),
                      Icon(
                        closed
                            ? Icons.folder_outlined
                            : Icons.folder_open_outlined,
                        size: 18,
                      ),
                    ],
                  ),
                ),
          title: Text(entry.name, maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: actions,
          onTap: folder != null
              ? () => widget.onToggle(folder)
              : () => widget.onSelect(project!),
        ),
      ),
    );
    return Padding(
      key: ValueKey(entry.id),
      padding: EdgeInsets.only(left: indent),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          dropLine(entry, after: false),
          Draggable<SidebarEntry>(
            data: entry,
            maxSimultaneousDrags: widget.canOrganize ? 1 : 0,
            onDragStarted: () => setState(() => dragging = true),
            onDragEnd: (_) {
              if (mounted) setState(() => dragging = false);
            },
            feedback: Material(
              color: _selection,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                child: Text(
                  entry.name,
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
            childWhenDragging: Opacity(opacity: 0.5, child: tile),
            child: tile,
          ),
          dropLine(entry, after: true),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = visibleRows();
    return Material(
      color: _background,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 28, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 0, 8),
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
                  IconButton(
                    tooltip: 'Quick Entry (⌘N)',
                    icon: const Icon(Icons.post_add, color: _mint),
                    onPressed: widget.enabled ? widget.onQuickEntry : null,
                  ),
                ],
              ),
            ),
            ListTile(
              dense: true,
              enabled: widget.enabled,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              selected: widget.selectedProject == Project.inbox.id,
              selectedTileColor: _selection,
              selectedColor: Colors.white,
              textColor: Colors.white70,
              iconColor: _mint,
              leading: const Icon(Icons.inbox_outlined, size: 20),
              title: const Text('Inbox'),
              onTap: () => widget.onSelect(Project.inbox),
            ),
            LayoutBuilder(
              builder: (context, constraints) => Wrap(
                children: [
                  for (final item in const [
                    ('Available', Icons.task_alt),
                    ('Tags', Icons.sell_outlined),
                    ('Forecast', Icons.calendar_month_outlined),
                    ('Flagged', Icons.outlined_flag),
                    ('Search', Icons.search),
                    ('History', Icons.history),
                    ('Review', Icons.fact_check_outlined),
                  ])
                    SizedBox(
                      width: constraints.maxWidth / 3,
                      child: Tooltip(
                        message: item.$1,
                        child: InkWell(
                          onTap: widget.enabled
                              ? () => widget.onView(item.$1)
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Column(
                              children: [
                                Icon(
                                  item.$2,
                                  size: 18,
                                  color: widget.view == item.$1
                                      ? Colors.white
                                      : _mint,
                                ),
                                Text(
                                  item.$1,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: widget.view == item.$1
                                        ? Colors.white
                                        : _mint,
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
            if (widget.view == 'Tags')
              Expanded(child: tagBrowser())
            else ...[
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Projects',
                      style: TextStyle(
                        color: _mint,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'New folder',
                    color: _mint,
                    icon: const Icon(
                      Icons.create_new_folder_outlined,
                      size: 19,
                    ),
                    onPressed: widget.canOrganize
                        ? () => widget.onNewFolder(null)
                        : null,
                  ),
                  IconButton(
                    tooltip: 'New project',
                    color: _mint,
                    icon: const Icon(Icons.add, size: 19),
                    onPressed: widget.enabled
                        ? () => widget.onNewProject(null)
                        : null,
                  ),
                ],
              ),
              Expanded(
                child: ListView(
                  children: [
                    for (final item in rows) row(item.entry, item.depth),
                  ],
                ),
              ),
            ],
            if (dragging)
              DragTarget<SidebarEntry>(
                key: const ValueKey('sidebar-root-drop'),
                onWillAcceptWithDetails: (details) =>
                    canMove(details.data, null),
                onAcceptWithDetails: (details) => widget.onMove(
                  details.data,
                  const SidebarDestination.inside(null),
                  null,
                ),
                builder: (context, candidates, rejected) => Material(
                  color: candidates.isEmpty ? _background : _selection,
                  child: const Padding(
                    padding: EdgeInsets.all(10),
                    child: Text(
                      'Move to top level',
                      style: TextStyle(color: _mint),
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
