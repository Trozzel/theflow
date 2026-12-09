import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theflow/inbox_store.dart';
import 'package:theflow/main.dart';

void main() {
  LiveTestWidgetsFlutterBinding();
  verifyInboxWorkflow();
}

void verifyInboxWorkflow() {
  testWidgets('capture, reopen and complete an Inbox task', (tester) async {
    final directory = await Directory.systemTemp.createTemp('theflow-inbox-');
    addTearDown(() => directory.delete(recursive: true));
    final path = directory.uri.resolve('tasks.sqlite').toFilePath();

    Future<void> openInbox() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Inbox(
            key: UniqueKey(),
            openStore: () async => InboxStore(path),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await openInbox();
    await tester.enterText(find.byType(TextField), 'Plan next week');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Plan next week'), findsOneWidget);

    await openInbox();
    expect(find.text('Plan next week'), findsOneWidget);
    await tester.tap(find.byTooltip('Complete Plan next week'));
    await tester.pumpAndSettle();
    expect(find.text('Plan next week'), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(await InboxStore(path).list(), isEmpty);
  });
  testWidgets('organize Inbox into a project and retain the task order', (
    tester,
  ) async {
    final dir = await Directory.systemTemp.createTemp('theflow-project-');
    addTearDown(() => dir.delete(recursive: true));
    final path = dir.uri.resolve('tasks.sqlite').toFilePath();
    Future<void> open() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Inbox(
            key: UniqueKey(),
            openStore: () async => InboxStore(path),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> add(String title) async {
      await tester.enterText(find.byType(TextField), title);
      await tap(find.text('Add'));
    }

    await open();
    await add('Review notes');
    await tap(find.byTooltip('New project'));
    await tester.enterText(find.byType(TextField).last, 'Research');
    await tap(find.text('Create'));
    await add('Draft outline');
    await tap(find.text('Inbox'));
    await tap(find.byTooltip('Actions for Review notes'));
    await tap(find.text('Move to project…'));
    await tap(find.widgetWithText(SimpleDialogOption, 'Research'));
    expect(find.text('Review notes'), findsNothing);
    await tap(find.text('Research'));
    await tap(find.byTooltip('Actions for Review notes'));
    await tap(find.text('Move up'));
    await open();
    await tap(find.text('Research'));
    expect(
      tester.getTopLeft(find.text('Review notes')).dy,
      lessThan(tester.getTopLeft(find.text('Draft outline')).dy),
    );
  });
}
