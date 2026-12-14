import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_store.dart';
import 'planner_dates.dart';
import 'project_order_icon.dart';
import 'row_menu.dart';

const _background = Color(0xff183a32);
const _mint = Color(0xffb5d8ba);
const _selection = Color(0xff31564a);

enum _Action { subfolder, project, rename, folder, root, up, down, delete }

class WorkspaceSidebar extends StatefulWidget {
  const WorkspaceSidebar({
    super.key,
    required this.entries,
    required this.showTags,
    required this.tags,
    required this.selectedTag,
    required this.untaggedOnly,
    required this.onTag,
    required this.onEditTag,
    required this.onTagAction,
    required this.onReorderTag,
    required this.collapsedTags,
    required this.onToggleTag,
    required this.selectedProject,
    required this.collapsed,
    required this.enabled,
    required this.canOrganize,
    required this.onSelect,
    required this.onNewFolder,
    required this.onNewProject,
    required this.onRename,
    required this.onDelete,
    required this.onToggle,
    required this.onMove,
    this.inboxDestinations = false,
    this.onDropTask,
  });

  final List<WorkspaceTag> tags;
  final int? selectedTag;
  final bool untaggedOnly;
  final void Function(int? id, {bool untagged}) onTag;
  final ValueChanged<int?> onEditTag;
  final void Function(WorkspaceTag, String) onTagAction;
  final void Function(int tag, int anchor, bool after) onReorderTag;
  final Set<int> collapsedTags;
  final ValueChanged<int> onToggleTag;
  final bool showTags;
  final bool inboxDestinations;
  final List<SidebarEntry> entries;
  final int selectedProject;
  final Set<int> collapsed;
  final bool enabled;
  final bool canOrganize;
  final ValueChanged<Project> onSelect;
  final ValueChanged<int?> onNewFolder;
  final ValueChanged<int?> onNewProject;
  final ValueChanged<SidebarEntry> onRename, onDelete;
  final ValueChanged<int> onToggle;
  final void Function(SidebarEntry, SidebarDestination, int?) onMove;
  final void Function(InboxTask, Project)? onDropTask;

  @override
  State<WorkspaceSidebar> createState() => _WorkspaceSidebarState();
}

class _WorkspaceSidebarState extends State<WorkspaceSidebar> {
  bool dragging = false;

  List<Widget> tagBrowser() {
    final children = <int?, List<WorkspaceTag>>{};
    for (final tag in widget.tags) (children[tag.parent] ??= []).add(tag);
    final seen = <int>{};
    final rows = <({WorkspaceTag tag, int depth})>[];
    void branch(int? parent, int depth) {
      for (final tag in children[parent] ?? const <WorkspaceTag>[]) {
        if (!seen.add(tag.id)) continue;
        rows.add((tag: tag, depth: depth));
        if (!widget.collapsedTags.contains(tag.id)) branch(tag.id, depth + 1);
      }
    }

    branch(null, 0);

    void reorder(int from, int to) {
      if (!widget.canOrganize || from == to) return;
      final source = rows[from].tag;
      final after = from < to;
      // Moving past a branch means moving past its parent and all descendants.
      // Only siblings crossed by the drag participate in this reorder.
      final crossed = after
          ? rows.getRange(from + 1, to + 1)
          : rows.getRange(to, from).toList().reversed;
      final sibling = crossed
          .where((row) => row.tag.parent == source.parent)
          .lastOrNull;
      if (sibling != null)
        widget.onReorderTag(source.id, sibling.tag.id, after);
    }

    Widget tagRow(int index) {
      final (:tag, :depth) = rows[index];
      final nested = children.containsKey(tag.id);
      final closed = widget.collapsedTags.contains(tag.id);
      final menu = PopupMenuButton<String>(
        tooltip: 'Organize ${tag.name}',
        enabled: widget.canOrganize,
        padding: EdgeInsets.zero,
        icon: const Icon(Icons.more_horiz, color: _mint, size: 16),
        onSelected: (action) => widget.onTagAction(tag, action),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'child', child: Text('New subtag…')),
          PopupMenuItem(value: 'rename', child: Text('Rename…')),
          PopupMenuItem(value: 'move', child: Text('Move tag…')),
          PopupMenuItem(value: 'delete', child: Text('Delete unused tag')),
        ],
      );
      return RowMenu(
        key: ValueKey(tag.id),
        menu: menu,
        child: ListTile(
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ReorderableDragStartListener(
                index: index,
                enabled: widget.canOrganize,
                child: Tooltip(
                  message: 'Drag to reorder ${tag.name}',
                  child: const MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 3, vertical: 8),
                      child: Icon(Icons.drag_indicator, size: 16),
                    ),
                  ),
                ),
              ),
              SizedBox(width: 28, child: menu),
            ],
          ),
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
                  onPressed: () => widget.onToggleTag(tag.id),
                  icon: Icon(closed ? Icons.chevron_right : Icons.expand_more),
                )
              : const Icon(Icons.sell_outlined, size: 17),
          selected: widget.selectedTag == tag.id,
          title: Text(tag.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: widget.enabled ? () => widget.onTag(tag.id) : null,
        ),
      );
    }

    return [
      SliverToBoxAdapter(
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
                  onPressed: widget.enabled
                      ? () => widget.onEditTag(null)
                      : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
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
          ],
        ),
      ),
      SliverReorderableList(
        onReorderItem: reorder,
        itemCount: rows.length,
        itemBuilder: (_, i) => tagRow(i),
        proxyDecorator: (child, _, _) =>
            Material(color: _background, elevation: 4, child: child),
      ),
    ];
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
          case _Action.delete:
            widget.onDelete(entry);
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
        const PopupMenuDivider(),
        PopupMenuItem(
          value: _Action.delete,
          child: Text(
            entry.folder != null ? 'Delete folder…' : 'Delete project…',
          ),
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
    Widget item(bool highlighted) => ListTile(
      dense: true,
      enabled: widget.enabled,
      minLeadingWidth: 20,
      horizontalTitleGap: 6,
      contentPadding: const EdgeInsets.only(left: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      selected: project?.id == widget.selectedProject,
      selectedTileColor: _selection,
      tileColor: highlighted ? _selection : null,
      selectedColor: Colors.white,
      textColor: Colors.white70,
      iconColor: _mint,
      leading: folder == null
          ? ProjectOrderIcon(project!.completion.approach)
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
                    closed ? Icons.folder_outlined : Icons.folder_open_outlined,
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
    );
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
        builder: (context, candidates, rejected) {
          final dropTask = widget.onDropTask;
          if (project == null || dropTask == null) {
            return item(candidates.isNotEmpty);
          }
          return DragTarget<InboxTask>(
            key: ValueKey(
              widget.inboxDestinations
                  ? 'inbox-project-drop-${project.id}'
                  : 'project-drop-${project.id}',
            ),
            onWillAcceptWithDetails: (details) =>
                widget.canOrganize &&
                details.data.project != project.id &&
                details.data.active,
            onAcceptWithDetails: (details) => dropTask(details.data, project),
            builder: (_, tasks, _) => item(tasks.isNotEmpty),
          );
        },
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
      child: ListTileTheme(
        textColor: Colors.white70,
        iconColor: _mint,
        selectedColor: Colors.white,
        selectedTileColor: _selection,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: CustomScrollView(
                  key: PageStorageKey(
                    widget.inboxDestinations
                        ? 'inbox-projects'
                        : widget.showTags
                        ? 'tags'
                        : 'projects',
                  ),
                  primary: false,
                  slivers: [
                    const SliverToBoxAdapter(child: SizedBox(height: 18)),
                    if (widget.showTags)
                      ...tagBrowser()
                    else ...[
                      SliverToBoxAdapter(
                        child: Row(
                          children: [
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(left: 12),
                                child: Text(
                                  !widget.inboxDestinations
                                      ? 'Projects'
                                      : 'File in project',
                                  style: const TextStyle(
                                    color: _mint,
                                    fontWeight: FontWeight.w600,
                                  ),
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
                      ),
                      if (widget.inboxDestinations && rows.isNotEmpty)
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(12, 0, 8, 8),
                            child: Text(
                              'Drag a task name onto a project.',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      SliverList.builder(
                        itemCount: rows.length,
                        itemBuilder: (_, index) {
                          final item = rows[index];
                          return row(item.entry, item.depth);
                        },
                      ),
                    ],
                    const SliverToBoxAdapter(child: SizedBox(height: 16)),
                  ],
                ),
              ),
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
      ),
    );
  }
}

class PerspectiveRail extends StatelessWidget {
  const PerspectiveRail({
    super.key,
    required this.view,
    required this.enabled,
    required this.nativeToolbar,
    required this.onView,
    required this.onQuickEntry,
    required this.appearance,
    required this.onAppearance,
    required this.onSettings,
  });

  static const width = 82.0;
  final String? view;
  final bool enabled, nativeToolbar;
  final ValueChanged<String?> onView;
  final VoidCallback onQuickEntry;
  final ThemeMode appearance;
  final ValueChanged<ThemeMode> onAppearance;
  final VoidCallback onSettings;

  Widget _label(String label, IconData icon, {bool selected = false}) => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: 2,
    children: [
      Icon(icon, size: 28, color: selected ? Colors.white : _mint),
      Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 11,
          color: selected ? Colors.white : Colors.white70,
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Material(
      color: const Color(0xff112e28),
      child: ListView(
        primary: false,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
        children: [
          if (!nativeToolbar)
            IconButton(
              tooltip: 'Quick Entry (⌘N)',
              icon: const Icon(Icons.add, color: _mint),
              onPressed: enabled ? onQuickEntry : null,
            ),
          for (final (destination, label, icon) in [
            (null, 'Inbox', Icons.inbox_outlined),
            ('Projects', 'Projects', Icons.account_tree_outlined),
            ('Available', 'Available', Icons.task_alt),
            ('Tags', 'Tags', Icons.sell_outlined),
            ('Forecast', 'Forecast', Icons.calendar_month_outlined),
            ('Flagged', 'Flagged', Icons.outlined_flag),
            ('History', 'History', Icons.history),
            ('Review', 'Review', Icons.fact_check_outlined),
            if (!nativeToolbar) ('Search', 'Search', Icons.search),
          ])
            ListTile(
              key: ValueKey('perspective-$label'),
              dense: true,
              enabled: enabled,
              minTileHeight: 50,
              minVerticalPadding: 4,
              contentPadding: const EdgeInsets.symmetric(horizontal: 2),
              selected: view == destination,
              selectedTileColor: _selection,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              title: _label(label, icon, selected: view == destination),
              onTap: enabled ? () => onView(destination) : null,
            ),
          if (!nativeToolbar) ...[
            const Divider(color: _selection),
            PopupMenuButton<ThemeMode>(
              tooltip: 'Appearance',
              enabled: enabled,
              onSelected: onAppearance,
              itemBuilder: (_) => [
                for (final mode in ThemeMode.values)
                  CheckedPopupMenuItem(
                    value: mode,
                    checked: mode == appearance,
                    child: Text(
                      mode.name[0].toUpperCase() + mode.name.substring(1),
                    ),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: _label('Appearance', Icons.brightness_6_outlined),
              ),
            ),
            IconButton(
              tooltip: 'Settings (⌘,)',
              icon: const Icon(Icons.settings_outlined, color: _mint),
              onPressed: enabled ? onSettings : null,
            ),
          ],
        ],
      ),
    ),
  );
}

class ReviewSidebar extends StatelessWidget {
  const ReviewSidebar({
    super.key,
    required this.reviews,
    required this.selectedId,
    required this.enabled,
    required this.onSelect,
  });

  final List<ProjectReview> reviews;
  final int? selectedId;
  final bool enabled;
  final ValueChanged<ProjectReview> onSelect;

  @override
  Widget build(BuildContext context) {
    final due = reviews.where((review) => review.due);
    final upcoming = reviews.where((review) => !review.due);
    Widget row(ProjectReview review) => ListTile(
      dense: true,
      enabled: enabled,
      selected: review.projectId == selectedId,
      selectedTileColor: _selection,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      title: Text(review.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: review.due
          ? null
          : Text('Next ${formatPlannerDate(context, review.next)}'),
      onTap: enabled ? () => onSelect(review) : null,
    );
    return Material(
      color: _background,
      child: ListTileTheme(
        textColor: Colors.white70,
        iconColor: _mint,
        selectedColor: Colors.white,
        child: ListView(
          primary: false,
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Text(
                'Ready for review',
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(color: _mint),
              ),
            ),
            for (final review in due) row(review),
            if (upcoming.isNotEmpty)
              ExpansionTile(
                key: const PageStorageKey('upcoming-reviews'),
                title: const Text('Upcoming'),
                initiallyExpanded: upcoming.any(
                  (r) => r.projectId == selectedId,
                ),
                textColor: _mint,
                collapsedTextColor: Colors.white70,
                iconColor: _mint,
                collapsedIconColor: _mint,
                shape: const Border(),
                collapsedShape: const Border(),
                children: [for (final review in upcoming) row(review)],
              ),
          ],
        ),
      ),
    );
  }
}

class SidebarDivider extends StatelessWidget {
  const SidebarDivider({
    super.key,
    required this.onResize,
    this.label = 'Resize sidebar',
    this.trailing = false,
  });

  final String label;
  final bool trailing;

  static const width = 8.0;
  final ValueChanged<double> onResize;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    onIncrease: () => onResize(trailing ? -16 : 16),
    onDecrease: () => onResize(trailing ? 16 : -16),
    child: Focus(
      onKeyEvent: (_, event) {
        if (event is KeyUpEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          onResize(-16);
        } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          onResize(16);
        } else {
          return KeyEventResult.ignored;
        }
        return KeyEventResult.handled;
      },
      child: Builder(
        builder: (context) => MouseRegion(
          cursor: SystemMouseCursors.resizeLeftRight,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onHorizontalDragUpdate: (details) => onResize(details.delta.dx),
            child: ColoredBox(
              color: trailing ? Colors.transparent : _background,
              child: SizedBox(
                width: width,
                height: double.infinity,
                child: Align(
                  alignment: trailing
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: Focus.of(context).hasFocus
                        ? _mint
                        : trailing
                        ? Theme.of(context).dividerColor
                        : _selection,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
