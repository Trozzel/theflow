import 'dart:io';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:theflow/inbox_store.dart';
import 'package:theflow/main.dart';
import 'package:theflow/workspace_sidebar.dart';

void main() {
  LiveTestWidgetsFlutterBinding();
  testWidgets('drag tag handle, reopen and undo', (tester) async {
    final directory = await Directory.systemTemp.createTemp(
      'theflow-tag-order-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final db = InboxStore('${directory.path}/tasks.sqlite');
    await db.saveTag(null, 'First');
    await db.saveTag(null, 'Second');
    Future<void> openTags() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Inbox(key: UniqueKey(), openStore: () async => db),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tags'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byTooltip('Drag to reorder Second'),
        80,
        scrollable: find.descendant(
          of: find.byType(WorkspaceSidebar),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
    }

    await openTags();
    final source = tester.getCenter(find.byTooltip('Drag to reorder Second'));
    final target = tester.getCenter(find.byTooltip('Drag to reorder First'));
    final drag = await tester.startGesture(
      source,
      kind: PointerDeviceKind.mouse,
    );
    for (var step = 1; step <= 12; step++) {
      await drag.moveTo(
        Offset.lerp(source, target - const Offset(0, 20), step / 12)!,
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    await drag.up();
    await tester.pumpAndSettle();
    expect((await db.listTags()).map((t) => t.name), ['Second', 'First']);
    await openTags();
    expect(
      tester.getTopLeft(find.text('Second')).dy,
      lessThan(tester.getTopLeft(find.text('First')).dy),
    );
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect((await db.listTags()).map((t) => t.name), ['First', 'Second']);
  });
}
