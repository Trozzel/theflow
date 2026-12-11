import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the same actions as the row's overflow button at the pointer.
class RowMenu<T> extends StatelessWidget {
  const RowMenu({super.key, required this.menu, required this.child});
  final PopupMenuButton<T> menu;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Future<void> open(Offset point) async {
      if (!menu.enabled) return;
      final overlay =
          Overlay.of(context).context.findRenderObject() as RenderBox;
      final position = overlay.globalToLocal(point);
      final result = await showMenu<T>(
        context: context,
        position: RelativeRect.fromRect(
          position & Size.zero,
          Offset.zero & overlay.size,
        ),
        items: menu.itemBuilder(context),
      );
      if (context.mounted && result != null) menu.onSelected?.call(result);
    }

    return Listener(
      onPointerDown: (event) {
        if (event.buttons == 1 && HardwareKeyboard.instance.isControlPressed)
          open(event.position);
      },
      child: GestureDetector(
        onSecondaryTapUp: (event) => open(event.globalPosition),
        child: child,
      ),
    );
  }
}
