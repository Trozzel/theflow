import 'package:material_ui/material_ui.dart';
import 'repeat_editor.dart' show calendarDate, twoDigits;

class PlannerDateField extends StatefulWidget {
  const PlannerDateField({
    required this.label,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });
  final String label;
  final String value;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  State<PlannerDateField> createState() => _PlannerDateFieldState();
}

class _PlannerDateFieldState extends State<PlannerDateField> {
  late final controller = TextEditingController(text: widget.value);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  DateTime get current =>
      DateTime.tryParse('${controller.text}Z') ?? DateTime.now();

  void apply(DateTime day, TimeOfDay time) {
    final value =
        '${calendarDate(day)} ${twoDigits(time.hour)}:${twoDigits(time.minute)}';
    controller.text = value;
    widget.onChanged(value);
  }

  Future<void> pickDate() async {
    final value = current;
    final day = await showDatePicker(
      context: context,
      initialDate: value,
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
    );
    if (mounted && day != null) apply(day, TimeOfDay.fromDateTime(value));
  }

  Future<void> pickTime() async {
    final value = current;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(value),
    );
    if (mounted && time != null) apply(value, time);
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    enabled: widget.enabled,
    decoration: InputDecoration(
      labelText: widget.label,
      helperText: 'YYYY-MM-DD HH:MM',
      border: const OutlineInputBorder(),
      suffixIcon: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Choose ${widget.label.toLowerCase()} date',
            onPressed: widget.enabled ? pickDate : null,
            icon: const Icon(Icons.calendar_today_outlined),
          ),
          IconButton(
            tooltip: 'Choose ${widget.label.toLowerCase()} time',
            onPressed: widget.enabled ? pickTime : null,
            icon: const Icon(Icons.schedule),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              tooltip: 'Clear ${widget.label.toLowerCase()} date',
              onPressed: widget.enabled
                  ? () {
                      controller.clear();
                      widget.onChanged('');
                    }
                  : null,
              icon: const Icon(Icons.clear),
            ),
        ],
      ),
    ),
    onChanged: widget.onChanged,
  );
}
