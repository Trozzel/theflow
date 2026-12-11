import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class InlineTaskName extends StatefulWidget {
  const InlineTaskName({
    super.key,
    required this.name,
    required this.enabled,
    required this.save,
  });
  final String name;
  final bool enabled;
  final Future<bool> Function(String name) save;

  @override
  State<InlineTaskName> createState() => _InlineTaskNameState();
}

class _InlineTaskNameState extends State<InlineTaskName> {
  final text = TextEditingController();
  bool editing = false;
  bool saving = false;
  bool missingName = false;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final value = text.text.trim();
    if (saving || !widget.enabled) return;
    if (value.isEmpty) {
      setState(() => missingName = true);
      return;
    }
    setState(() => saving = true);
    final saved = value == widget.name || await widget.save(value);
    if (mounted)
      setState(() {
        saving = false;
        editing = !saved;
      });
  }

  @override
  Widget build(BuildContext context) {
    if (!editing)
      return Tooltip(
        message: 'Rename task',
        child: InkWell(
          onTap: widget.enabled
              ? () {
                  text.value = TextEditingValue(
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
              : null,
          child: Text(widget.name),
        ),
      );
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
      child: TextField(
        controller: text,
        autofocus: true,
        readOnly: saving,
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
        onChanged: (_) {
          if (missingName) setState(() => missingName = false);
        },
        onSubmitted: (_) => submit(),
        onTapOutside: (_) {
          if (!saving) setState(() => editing = false);
        },
      ),
    );
  }
}
