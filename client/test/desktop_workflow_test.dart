import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:theflow/main.dart';
import 'package:theflow/inbox_store.dart';
import 'package:theflow/workspace_sidebar.dart';

void main() {
  LiveTestWidgetsFlutterBinding();
  testWidgets('review projects in place, advance, and undo', (tester) async {
    final dir = await Directory.systemTemp.createTemp('theflow-review-queue-');
    addTearDown(() => dir.delete(recursive: true));
    final store = InboxStore('${dir.path}/tasks.sqlite');
    final garden = await store.createProject('Garden');
    final workshop = await store.createProject('Workshop');
    await store.capture('Water seedlings', garden.id);
    await store.capture('Sharpen tools', workshop.id);
    await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
    await tester.pumpAndSettle();

    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    final review = find.byKey(const ValueKey('perspective-Review'));
    final queue = find.byType(ReviewSidebar);
    Finder project(String name) => find.descendant(
      of: queue,
      matching: find.widgetWithText(ListTile, name),
    );
    await tap(review);
    expect(find.text('Water seedlings'), findsOneWidget);
    expect(find.text('Project 1 of 2'), findsOneWidget);
    await tap(project('Workshop'));
    expect(find.text('Sharpen tools'), findsOneWidget);
    expect(find.text('Water seedlings'), findsNothing);
    expect(tester.widget<ListTile>(review).selected, isTrue);
    await tap(find.byTooltip('Previous project'));
    expect(find.text('Water seedlings'), findsOneWidget);
    await tap(find.text('Mark Reviewed'));
    expect(find.text('Sharpen tools'), findsOneWidget);
    expect(project('Garden'), findsNothing);
    expect(find.text('Project 1 of 1'), findsOneWidget);
    expect(
      (await store.reviews()).singleWhere((r) => r.projectId == garden.id).due,
      isFalse,
    );

    await tap(find.byTooltip('Undo'));
    expect(project('Garden'), findsOneWidget);
    expect(find.text('Sharpen tools'), findsOneWidget);
    await tap(project('Garden'));
    expect(find.text('Water seedlings'), findsOneWidget);
    expect(tester.widget<ListTile>(review).selected, isTrue);
  });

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
      await tester.tap(find.text('Mark Reviewed'));
      await tester.pumpAndSettle();
      expect(find.text('No projects due for review'), findsOneWidget);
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
      expect(find.text('No projects due for review'), findsOneWidget);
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
