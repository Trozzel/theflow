import 'package:material_ui/material_ui.dart';
import 'inbox_store.dart';
import 'planner_dates.dart';

class PlannerDateField extends StatefulWidget {
  const PlannerDateField({
    required this.kind,
    required this.store,
    this.zone,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });
  final PlannerDateKind kind;
  final InboxStore store;
  final String? zone;
  final String value;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  State<PlannerDateField> createState() => _PlannerDateFieldState();
}

class _PlannerDateFieldState extends State<PlannerDateField> {
  late final controller = TextEditingController(text: widget.value);
  final focus = FocusNode();
  String? inputError;

  @override
  void didUpdateWidget(PlannerDateField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!focus.hasFocus &&
        widget.value != oldWidget.value &&
        controller.text != widget.value) {
      controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    focus.dispose();
    controller.dispose();
    super.dispose();
  }

  Future<String> normalize(String input) =>
      widget.store.normalizeDate(widget.kind, input, zone: widget.zone);

  Future<DateTime?> pickerValue() async {
    final input = controller.text.trim();
    if (input.isNotEmpty) {
      try {
        return DateTime.parse('${await normalize(input)}Z');
      } on StateError {
        // Open on today's default if the current text cannot be parsed.
      }
    }
    try {
      return DateTime.parse('${await normalize('today')}Z');
    } on StateError catch (error) {
      if (mounted) setState(() => inputError = error.message);
      return null;
    }
  }

  Future<void> submit(String input) async {
    if (input.trim().isEmpty) return;
    try {
      final value = await normalize(input);
      if (mounted && widget.enabled && controller.text == input) {
        controller.text = value;
        change(value);
      }
    } on StateError catch (error) {
      if (mounted && controller.text == input) {
        setState(() => inputError = error.message);
      }
    }
  }

  void change(String value) {
    if (inputError != null) setState(() => inputError = null);
    widget.onChanged(value);
  }

  void apply(DateTime day, TimeOfDay time) {
    final value =
        '${calendarDate(day)} ${twoDigits(time.hour)}:${twoDigits(time.minute)}';
    controller.text = value;
    change(value);
  }

  Future<void> pickDate() async {
    final value = await pickerValue();
    if (!mounted ||
        !widget.enabled ||
        value == null ||
        ModalRoute.of(context)?.isCurrent != true)
      return;
    final day = await showDatePicker(
      context: context,
      initialDate: value,
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
    );
    if (mounted && day != null) apply(day, TimeOfDay.fromDateTime(value));
  }

  Future<void> pickTime() async {
    final value = await pickerValue();
    if (!mounted ||
        !widget.enabled ||
        value == null ||
        ModalRoute.of(context)?.isCurrent != true)
      return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(value),
    );
    if (mounted && time != null) apply(value, time);
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    focusNode: focus,
    readOnly: !widget.enabled,
    decoration: InputDecoration(
      labelText: widget.kind.label,
      helperText: 'Try tomorrow at 4pm or next week',
      helperMaxLines: 2,
      errorText: inputError,
      errorMaxLines: 3,
      border: const OutlineInputBorder(),
      suffixIcon: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Choose ${widget.kind.name} date',
            onPressed: widget.enabled ? pickDate : null,
            icon: const Icon(Icons.calendar_today_outlined),
          ),
          IconButton(
            tooltip: 'Choose ${widget.kind.name} time',
            onPressed: widget.enabled ? pickTime : null,
            icon: const Icon(Icons.schedule),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              tooltip: 'Clear ${widget.kind.name} date',
              onPressed: widget.enabled
                  ? () {
                      controller.clear();
                      change('');
                    }
                  : null,
              icon: const Icon(Icons.clear),
            ),
        ],
      ),
    ),
    onChanged: change,
    onSubmitted: submit,
  );
}
