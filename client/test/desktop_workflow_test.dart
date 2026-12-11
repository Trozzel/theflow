import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:theflow/main.dart';
import 'package:theflow/inbox_store.dart';

void main() {
  LiveTestWidgetsFlutterBinding();
  testWidgets(
    'Quick Entry from Review keeps the view and creates one undoable task',
    (tester) async {
      final dir = await Directory.systemTemp.createTemp('theflow-review-');
      addTearDown(() => dir.delete(recursive: true));
      final store = InboxStore('${dir.path}/tasks.sqlite');
      await store.createProject('Spring garden');
      await tester.pumpWidget(
        MaterialApp(home: Inbox(openStore: () async => store)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review'));
      await tester.pumpAndSettle();
      expect(find.text('Ready for review'), findsOneWidget);
      await tester.tap(find.byTooltip('Mark reviewed'));
      await tester.pumpAndSettle();
      expect(find.text('Upcoming'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Task name'),
        'Buy seeds',
      );
      await tester.pump();
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      expect(find.text('Upcoming'), findsOneWidget);
      expect((await store.list()).single.name, 'Buy seeds');
      await tester.tap(find.text('Inbox').first);
      await tester.pumpAndSettle();
      final click = await tester.startGesture(
        tester.getCenter(find.text('Buy seeds')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await click.up();
      await tester.pumpAndSettle();
      expect(find.text('Task details'), findsOneWidget);
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Undo'));
      await tester.pumpAndSettle();
      expect(await store.list(), isEmpty);
    },
  );
}
