import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'capture_field.dart';

class InlineTaskName extends StatefulWidget {
  const InlineTaskName({
    super.key,
    required this.name,
    required this.tags,
    required this.enabled,
    required this.save,
    this.onSelect,
  });
  final String name;
  final Map<int, String> tags;
  final bool enabled;
  final VoidCallback? onSelect;
  final Future<bool> Function(String name, Set<int> tags, Set<String> newTags)
  save;

  @override
  State<InlineTaskName> createState() => _InlineTaskNameState();
}

class _InlineTaskNameState extends State<InlineTaskName> {
  final draft = CaptureDraft();
  bool editing = false;
  bool saving = false;
  bool missingName = false;

  @override
  void dispose() {
    draft.text.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (saving || !widget.enabled) return;
    final unchanged =
        draft.text.text.trim() == widget.name &&
        draft.tags.isEmpty &&
        draft.newTags.isEmpty;
    final resolved = draft.resolve(widget.tags);
    if (!unchanged && resolved.name.isEmpty) {
      setState(() => missingName = true);
      return;
    }
    setState(() => saving = true);
    final saved =
        unchanged ||
        await widget.save(resolved.name, resolved.tags, draft.newTags);
    if (mounted)
      setState(() {
        saving = false;
        editing = !saved;
      });
  }

  @override
  Widget build(BuildContext context) {
    if (!editing) {
      void rename() {
        draft.clear();
        draft.text.value = TextEditingValue(
          text: widget.name,
          selection: TextSelection(
            baseOffset: 0,
            extentOffset: widget.name.length,
          ),
        );
        setState(() {
          editing = true;
          missingName = false;
        });
      }

      final select = widget.onSelect;
      return Tooltip(
        message: select == null ? 'Rename task' : 'Double-click to rename task',
        child: InkWell(
          onTap: select ?? (widget.enabled ? rename : null),
          onDoubleTap: select != null && widget.enabled ? rename : null,
          child: Text(widget.name),
        ),
      );
    }
    return Focus(
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape &&
            !saving) {
          setState(() => editing = false);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: CaptureField(
        draft: draft,
        projects: const [],
        tags: widget.tags,
        enabled: true,
        autofocus: true,
        readOnly: saving || !widget.enabled,
        decoration: InputDecoration(
          isDense: true,
          labelText: 'Task name',
          errorText: missingName ? 'Enter a task name' : null,
          suffixIcon: IconButton(
            tooltip: 'Save name',
            onPressed: widget.enabled && !saving ? submit : null,
            icon: const Icon(Icons.check, size: 18),
          ),
        ),
        onChanged: () => setState(() => missingName = false),
        onSubmit: submit,
        onTapOutside: (_) {
          if (!saving) setState(() => editing = false);
        },
      ),
    );
  }
}
