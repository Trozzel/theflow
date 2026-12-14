import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'entry_capitalization.dart';
import 'inbox_store.dart';

class CaptureDraft {
  final text = TextEditingController();
  final tags = <int>{};
  final newTags = <String>{};
  int? project;

  void clear() {
    text.clear();
    tags.clear();
    newTags.clear();
    project = null;
  }

  ({String name, int? project, Set<int> tags}) resolve(
    Map<int, String> names, {
    List<Project> projects = const [],
  }) {
    var destination = project;
    final assigned = {...tags};
    final input = text.text;
    final title = StringBuffer();
    var copied = 0;
    // Resolve whole, unambiguous names. Advance past multi-word matches.
    for (final marker in RegExp(r'(?:^|\s)([#@])').allMatches(input)) {
      if (marker.start < copied) continue;
      final tail = input.substring(marker.end);
      final projectToken = marker[1] == '@';
      final choices = projectToken
          ? {for (final p in projects) p.id: p.name}
          : names;
      final matches = choices.entries.where((entry) {
        final length = entry.value.length;
        return length > 0 &&
            tail.length >= length &&
            tail.substring(0, length).toLowerCase() ==
                entry.value.toLowerCase() &&
            (tail.length == length || tail[length].trim().isEmpty);
      }).toList()..sort((a, b) => b.value.length.compareTo(a.value.length));
      if (matches.isEmpty ||
          (matches.length > 1 &&
              matches[0].value.length == matches[1].value.length))
        continue;
      final match = matches.first;
      if (projectToken) {
        destination = match.key;
      } else {
        assigned.add(match.key);
      }
      title.write(input.substring(copied, marker.start));
      copied = marker.end + match.value.length;
    }
    title.write(input.substring(copied));
    return (
      name: title.toString().trim(),
      project: destination,
      tags: assigned,
    );
  }

  Future<void> save(
    InboxStore store,
    List<Project> projects,
    Map<int, String> names,
    int fallback, {
    String due = '',
    String deferred = '',
    String notes = '',
  }) async {
    final resolved = resolve(names, projects: projects);
    if (resolved.name.isEmpty) throw StateError('Enter a task name.');
    await store.quickEntry(
      resolved.name,
      resolved.project ?? fallback,
      due,
      deferred,
      resolved.tags,
      newTags: newTags,
      notes: notes,
    );
  }
}

typedef _Choice = ({
  int? id,
  String name,
  bool project,
  TextEditingValue source,
  int start,
  int end,
});

class CaptureField extends StatefulWidget {
  const CaptureField({
    super.key,
    required this.draft,
    required this.projects,
    required this.tags,
    required this.enabled,
    required this.onChanged,
    required this.onSubmit,
    required this.decoration,
    this.focusNode,
    this.autofocus = false,
    this.showAssignments = true,
    this.readOnly = false,
    this.onTapOutside,
  });
  final CaptureDraft draft;
  final List<Project> projects;
  final Map<int, String> tags;
  final bool enabled, autofocus, showAssignments, readOnly;
  final VoidCallback onChanged, onSubmit;
  final InputDecoration decoration;
  final FocusNode? focusNode;
  final TapRegionCallback? onTapOutside;
  @override
  State<CaptureField> createState() => _CaptureFieldState();
}

class _CaptureFieldState extends State<CaptureField> {
  final _localFocus = FocusNode();
  FocusNode get focus => widget.focusNode ?? _localFocus;

  @override
  void dispose() {
    _localFocus.dispose();
    super.dispose();
  }

  Iterable<_Choice> choices(TextEditingValue value) sync* {
    if (widget.readOnly || !widget.enabled) return;
    final cursor = value.selection.extentOffset;
    if (cursor < 0 ||
        !value.selection.isCollapsed ||
        !value.composing.isCollapsed)
      return;
    final match = RegExp(
      r'(?:^|\s)([#@])([^#@\n]*)$',
    ).firstMatch(value.text.substring(0, cursor));
    if (match == null) return;
    final query = match[2]!;
    final project = match[1] == '@';
    final start = cursor - query.length - 1;
    // Include the rest of the current word when completing in its middle.
    final end =
        cursor +
        RegExp(r'^\S*').firstMatch(value.text.substring(cursor))![0]!.length;
    final names = project
        ? {for (final p in widget.projects) p.id: p.name}
        : widget.tags;
    for (final entry in names.entries) {
      if (entry.value.toLowerCase().startsWith(query.toLowerCase())) {
        yield (
          id: entry.key,
          name: entry.value,
          project: project,
          source: value,
          start: start,
          end: end,
        );
      }
    }
    if (!project &&
        query.trim().isNotEmpty &&
        query == query.trim() &&
        !names.values.any((n) => n.toLowerCase() == query.toLowerCase())) {
      yield (
        id: null,
        name: query,
        project: false,
        source: value,
        start: start,
        end: end,
      );
    }
  }

  void choose(_Choice choice) {
    if (!widget.enabled || widget.readOnly) return;
    final draft = widget.draft;
    if (choice.project) {
      draft.project = choice.id;
    } else if (choice.id != null) {
      draft.tags.add(choice.id!);
    } else {
      draft.newTags.add(choice.name);
    }
    draft.text.value = TextEditingValue(
      text: choice.source.text.replaceRange(choice.start, choice.end, ''),
      selection: TextSelection.collapsed(offset: choice.start),
    );
    widget.onChanged();
    focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final draft = widget.draft;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Autocomplete<_Choice>(
          focusNode: focus,
          textEditingController: draft.text,
          displayStringForOption: (c) => c.id == null
              ? 'Create tag “${c.name}”'
              : '${c.project ? '@' : '#'}${c.name}',
          optionsMaxHeight: 168,
          optionsBuilder: (value) => choices(value).toList(),
          onSelected: choose,
          fieldViewBuilder: (context, controller, node, accept) =>
              CallbackShortcuts(
                bindings: {
                  if (choices(controller.value).isNotEmpty)
                    const SingleActivator(LogicalKeyboardKey.tab): accept,
                },
                child: TextField(
                  textCapitalization: TextCapitalization.sentences,
                  inputFormatters: initialCapitalization,
                  controller: controller,
                  focusNode: node,
                  enabled: widget.enabled,
                  readOnly: widget.readOnly,
                  autofocus: widget.autofocus,
                  decoration: widget.decoration,
                  onChanged: (_) => widget.onChanged(),
                  onSubmitted: (_) => widget.onSubmit(),
                  onTapOutside: widget.onTapOutside,
                ),
              ),
        ),
        TextFieldTapRegion(
          child: Wrap(
            spacing: 4,
            children: [
              if (widget.showAssignments && draft.project != null)
                chip(
                  '@${widget.projects.where((p) => p.id == draft.project).firstOrNull?.name ?? 'Project'}',
                  () => draft.project = null,
                ),
              if (widget.showAssignments)
                for (final id in draft.tags)
                  chip('#${widget.tags[id]}', () => draft.tags.remove(id)),
              for (final name in draft.newTags)
                chip('#$name', () => draft.newTags.remove(name)),
            ],
          ),
        ),
      ],
    );
  }

  Widget chip(String label, VoidCallback remove) => InputChip(
    label: Text(label),
    onDeleted: widget.enabled && !widget.readOnly
        ? () {
            remove();
            widget.onChanged();
          }
        : null,
  );
}
