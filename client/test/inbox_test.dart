import 'dart:ui' show PointerDeviceKind;
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theflow/inbox_store.dart';
import 'package:theflow/main.dart';
import 'package:theflow/workspace_sidebar.dart';

void main() {
  LiveTestWidgetsFlutterBinding();
  verifyInboxWorkflow();

  test(
    'Watch captures are committed before acknowledgment and deduplicated',
    () async {
      final directory = await Directory.systemTemp.createTemp('theflow-watch-');
      addTearDown(() => directory.delete(recursive: true));
      final store = InboxStore(
        directory.uri.resolve('tasks.sqlite').toFilePath(),
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const id = '2849acf1-56be-410e-9d04-d005e4946aae';
      var acknowledged = 0;
      messenger.setMockMethodCallHandler(InboxStore.watchInbox, (call) async {
        if (call.method == 'pending') {
          return [
            {'id': id, 'name': 'Captured on Watch'},
          ];
        }
        expect(call.method, 'acknowledge');
        expect(call.arguments, id);
        expect((await store.list()).single.name, 'Captured on Watch');
        expect(await store.pendingSyncActions(), hasLength(1));
        acknowledged++;
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(InboxStore.watchInbox, null);
      });
      expect(await store.receiveWatchCaptures(), isTrue);
      expect(await store.receiveWatchCaptures(), isTrue);
      expect(acknowledged, 2);
    },
  );
}

Future<void> settleInspector(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 800));
  await tester.pumpAndSettle();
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
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Plan next week'), findsOneWidget);
  });
  testWidgets('organize Inbox into a project and retain the task order', (
    tester,
  ) async {
    final dir = await Directory.systemTemp.createTemp('theflow-project-');
    addTearDown(() => dir.delete(recursive: true));
    final path = dir.uri.resolve('tasks.sqlite').toFilePath();
    await tester.binding.setSurfaceSize(const Size(800, 760));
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
    await tap(find.byKey(const ValueKey('perspective-Projects')));
    await tap(find.byTooltip('New project'));
    await tester.enterText(find.byType(TextField).last, 'Research');
    await tap(find.text('Create'));
    await add('Draft outline');
    await tap(find.text('Inbox'));
    await tap(find.byTooltip('Actions for Review notes'));
    await tap(find.text('Move to project…'));
    await tap(find.widgetWithText(SimpleDialogOption, 'Research'));
    await tap(find.byTooltip('Undo'));
    expect(find.text('Review notes'), findsOneWidget);
    await tap(find.byTooltip('Actions for Review notes'));
    await tap(find.text('Move to project…'));
    await tap(find.widgetWithText(SimpleDialogOption, 'Research'));
    expect(find.text('Review notes'), findsNothing);
    await tap(find.byKey(const ValueKey('perspective-Projects')));
    await tap(find.byTooltip('Actions for Review notes'));
    await tap(find.text('Move up'));
    await open();
    await tap(find.byKey(const ValueKey('perspective-Projects')));
    expect(
      tester.getTopLeft(find.text('Review notes')).dy,
      lessThan(tester.getTopLeft(find.text('Draft outline')).dy),
    );
  });
  testWidgets('inspector saves, clears and undoes changes after reopening', (
    tester,
  ) async {
    final directory = await Directory.systemTemp.createTemp(
      'theflow-inspector-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final db = InboxStore(directory.uri.resolve('tasks.sqlite').toFilePath());
    await db.capture('Initial name');

    Future<void> open() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Inbox(key: UniqueKey(), openStore: () async => db),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Finder field(String label) => find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == label,
    );

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 760);
    await tester.binding.setSurfaceSize(const Size(1200, 760));
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await open();
    await tap(find.byTooltip('Actions for Initial name'));
    await tap(find.text('Task details').last);
    expect(find.text('Projects'), findsOneWidget);
    expect(find.text('Task details'), findsOneWidget);
    tester.view.physicalSize = const Size(580, 760);
    await tester.pumpAndSettle();
    expect(find.text('Task details'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Initial name'), findsNothing);
    await tester.enterText(field('Name'), 'New name');
    await tester.enterText(field('Due'), '2026-12-12 15:00');
    await tester.enterText(field('Deferred'), '2026-12-11 09:00');
    await settleInspector(tester);
    expect(
      tester.widget<TextField>(field('Deferred')).focusNode!.hasFocus,
      isTrue,
    );

    await open();
    expect(find.textContaining('Due 12/12/2026 3:00 PM'), findsOneWidget);
    expect(find.textContaining('Deferred 12/11/2026 9:00 AM'), findsOneWidget);
    await tap(find.byTooltip('Actions for New name'));
    await tap(find.text('Task details').last);
    await tap(find.byTooltip('Clear due date'));
    await settleInspector(tester);
    expect((await db.list()).single.due, isNull);
    expect((await db.list()).single.deferred, '2026-12-11 09:00');
    await tap(find.byTooltip('Clear deferred date'));
    await settleInspector(tester);
    expect((await db.list()).single.deferred, isNull);
    await tester.scrollUntilVisible(
      field('Name'),
      -160,
      scrollable: find.ancestor(
        of: field('Deferred'),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.enterText(field('Name'), '');
    await tap(find.byTooltip('Back to tasks'));
    expect(find.text('Discard unsaved changes?'), findsOneWidget);
    await tap(find.text('Discard'));
    expect(find.text('New name'), findsOneWidget);
    await tap(find.byTooltip('Undo'));
    await tap(find.byTooltip('Undo'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(find.text('Initial name'), findsOneWidget);
    expect((await db.list()).single.due, isNull);
  });
  testWidgets('configure a weekly repeat, reopen, complete and undo', (
    tester,
  ) async {
    final directory = await Directory.systemTemp.createTemp('theflow-repeat-');
    addTearDown(() => directory.delete(recursive: true));
    final db = InboxStore(directory.uri.resolve('tasks.sqlite').toFilePath());
    const zoneChannel = MethodChannel('theflow/device_timezone');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      zoneChannel,
      (_) async => 'America/New_York',
    );
    addTearDown(() => messenger.setMockMethodCallHandler(zoneChannel, null));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 1100);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await db.capture('Weekly review');

    Future<void> open() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Inbox(key: UniqueKey(), openStore: () async => db),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder target) async {
      if (target.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          target,
          150,
          scrollable: find.byType(Scrollable).last,
        );
      }
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await open();
    await tap(find.byTooltip('Actions for Weekly review'));
    await tap(find.text('Task details').last);
    await tap(find.byTooltip('Choose due date'));
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tap(
      find.descendant(
        of: find.byType(DatePickerDialog),
        matching: find.text('Cancel'),
      ),
    );
    await tap(find.byTooltip('Choose due time'));
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tap(
      find.descendant(
        of: find.byType(TimePickerDialog),
        matching: find.text('Cancel'),
      ),
    );
    final due = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == 'Due',
    );
    await tester.enterText(due, '2027-03-09 09:00');
    await tap(find.text('Add repetition'));
    await tap(find.text('Tue'));
    await tap(find.text('Wed'));
    await settleInspector(tester);

    await open();
    expect((await db.list()).single.repeat?['zone'], 'America/New_York');
    await tap(find.byTooltip('Actions for Weekly review'));
    await tap(find.text('Task details').last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Due 03/10/2027 9:00 AM'), findsOneWidget);
    await tap(find.byTooltip('Back to tasks'));
    await tap(find.byTooltip('Complete Weekly review'));
    expect((await db.list()).single.due, '2027-03-10 09:00');
    await tap(find.byTooltip('Undo'));
    expect((await db.list()).single.due, '2027-03-09 09:00');
  });
  testWidgets(
    'nesting by drag preserves children and prevents cycles',
    (tester) async {
      final dir = await Directory.systemTemp.createTemp('nest-drag-');
      addTearDown(() => dir.delete(recursive: true));
      final db = InboxStore('${dir.path}/tasks.sqlite');
      await db.capture('Garden');
      await db.capture('Plant');
      final parent = (await db.list()).first;
      final child = (await db.list()).last;
      await db.capture('Dig', child.project, child.key);
      await tester.pumpWidget(
        MaterialApp(home: Inbox(openStore: () async => db)),
      );
      await tester.pumpAndSettle();
      final touch =
          Theme.of(tester.element(find.byType(Inbox))).platform ==
          TargetPlatform.iOS;
      Future<void> drag(String from, String to) async {
        final start = tester.getCenter(find.text(from));
        final end = tester.getCenter(find.text(to));
        final gesture = await tester.startGesture(
          start,
          kind: touch ? PointerDeviceKind.touch : PointerDeviceKind.mouse,
        );
        if (touch) await tester.pump(const Duration(milliseconds: 600));
        await gesture.moveBy(Offset(0, end.dy > start.dy ? 24 : -24));
        await tester.pump();
        await gesture.moveTo(end);
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
      }

      await drag('Plant', 'Garden');
      Future<int?> parentOf(String name) async =>
          (await db.list()).singleWhere((t) => t.name == name).parent;
      expect(await parentOf('Plant'), parent.key);
      expect(await parentOf('Dig'), child.key);
      await drag('Garden', 'Dig');
      expect(await parentOf('Garden'), isNull);
      expect(find.text('Retry'), findsNothing);
      await tester.tap(find.byTooltip('Undo'));
      await tester.pumpAndSettle();
      expect(await parentOf('Plant'), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.iOS,
    }),
  );

  testWidgets(
    'sequential project shows inherited blockers and restores them on undo',
    (tester) async {
      final folder = await Directory.systemTemp.createTemp('theflow-outline-');
      addTearDown(() => folder.delete(recursive: true));
      final db = InboxStore(folder.uri.resolve('tasks.sqlite').toFilePath());
      final project = await db.createProject('Wedding');
      await db.capture('Book venue', project.id);
      await db.capture('Send invitations', project.id);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1160, 840);
      await tester.binding.setSurfaceSize(const Size(1160, 840));
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(home: Inbox(openStore: () async => db)),
      );
      await tester.pumpAndSettle();

      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('perspective-Projects')));
      await tap(find.byTooltip('Project settings'));
      await tap(find.text('Parallel'));
      await tap(find.text('Sequential'));
      await settleInspector(tester);
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, 'Wedding'),
          matching: find.byTooltip('Sequential project'),
        ),
        findsOneWidget,
      );
      expect(find.text('Blocked by Book venue'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text('Send invitations'),
          matching: find.byWidgetPredicate(
            (w) => w is Opacity && w.opacity == 0.62,
          ),
        ),
        findsOneWidget,
      );
      await tap(find.byTooltip('Hide blocked tasks'));
      expect(find.text('Send invitations'), findsNothing);
      expect(find.text('Book venue'), findsOneWidget);
      await tap(find.byTooltip('Show blocked tasks'));
      expect(find.text('Send invitations'), findsOneWidget);
      await tap(find.byTooltip('Back to tasks'));
      await tap(find.byTooltip('Complete Book venue'));
      expect(find.text('Blocked by Book venue'), findsNothing);
      await tap(find.byTooltip('Undo'));
      expect(find.text('Blocked by Book venue'), findsOneWidget);

      await tap(find.byTooltip('Actions for Book venue'));
      await tap(find.text('Add subtask…'));
      await tester.enterText(find.byType(TextField).last, 'Call venue');
      await tap(find.widgetWithText(FilledButton, 'Add').last);
      expect(find.text('Call venue'), findsOneWidget);
      await tap(find.byTooltip('Collapse Book venue'));
      expect(find.text('Call venue'), findsNothing);
      await tap(find.byTooltip('Expand Book venue'));
      await tap(find.byTooltip('Actions for Call venue'));
      await tap(find.text('Move out one level'));
      expect(
        (await db.list(
          project.id,
        )).singleWhere((task) => task.name == 'Call venue').parent,
        isNull,
      );
      await tap(find.byTooltip('Actions for Call venue'));
      await tap(find.text('Move under task…'));
      await tap(find.widgetWithText(SimpleDialogOption, 'Book venue'));

      final outline = tester.widget<ReorderableListView>(
        find.byType(ReorderableListView),
      );
      outline.onReorderItem!(0, 2);
      await tester.pumpAndSettle();
      expect(find.text('Blocked by Send invitations'), findsNWidgets(2));
      await tap(find.byTooltip('Undo'));
      expect(
        (await db.list(
          project.id,
        )).singleWhere((task) => task.name == 'Call venue').parent,
        (await db.list(
          project.id,
        )).singleWhere((task) => task.name == 'Book venue').key,
      );

      tester.view.physicalSize = const Size(580, 780);
      await tester.pumpAndSettle();
      await tap(find.byTooltip('Actions for Book venue'));
      await tap(find.text('Task details').last);
      expect(find.text('Task details'), findsOneWidget);
      expect(find.byTooltip('Project settings'), findsNothing);
      await tap(find.byTooltip('Back to tasks'));
      await tap(find.byTooltip('Complete Call venue'));
      expect(find.text('Blocked by Book venue'), findsOneWidget);
      await tap(find.byTooltip('Complete Book venue'));
      expect(find.text('Blocked by Book venue'), findsNothing);
    },
  );

  testWidgets('daily planning views edit, complete and undo a tagged task', (
    tester,
  ) async {
    final dir = await Directory.systemTemp.createTemp('theflow-planning-');
    addTearDown(() => dir.delete(recursive: true));
    final db = InboxStore(dir.uri.resolve('tasks.sqlite').toFilePath());
    await db.capture('Pick up order');
    await db.saveTag(null, 'Errands');
    final tags = await db.tags();
    final task = (await db.list()).single;
    final yesterday = DateTime.now()
        .subtract(const Duration(days: 2))
        .toIso8601String()
        .substring(0, 10);
    await db.edit(
      task,
      task.name,
      '$yesterday 09:00',
      '',
      tags: {tags.keys.firstWhere((key) => tags[key] == 'Errands')},
    );
    await db.capture('Call the dentist');
    await tester.pumpWidget(
      MaterialApp(home: Inbox(openStore: () async => db)),
    );
    await tester.pumpAndSettle();
    final sidebar = find.byType(WorkspaceSidebar);
    Future<void> tapSidebar(Finder finder) async {
      await tester.scrollUntilVisible(
        finder,
        80,
        scrollable: find.descendant(
          of: sidebar,
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> view(String name) async {
      await tester.tap(find.byKey(ValueKey('perspective-$name')));
      await tester.pumpAndSettle();
    }

    await view('Available');
    expect(find.text('Pick up order'), findsOneWidget);
    await view('Tags');
    await tapSidebar(find.byKey(const ValueKey('sidebar-untagged')));
    expect(find.text('Pick up order'), findsNothing);
    expect(find.text('Call the dentist'), findsOneWidget);
    final tag = tags.keys.firstWhere((id) => tags[id] == 'Errands');
    expect(tags.values, isNot(contains('Inbox')));
    await tapSidebar(find.byKey(ValueKey('sidebar-tag-$tag')));
    expect(find.text('Pick up order'), findsOneWidget);
    expect(find.text('Call the dentist'), findsNothing);
    await view('Forecast');
    expect(find.text('Overdue'), findsOneWidget);
    await tester.tap(find.byTooltip('Complete task'));
    await tester.pumpAndSettle();
    expect(find.text('Pick up order'), findsNothing);
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Pick up order'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('flag, search, rename and inspect history on Mac', (
    tester,
  ) async {
    final directory = await Directory.systemTemp.createTemp(
      'theflow-flag-history-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final db = InboxStore(directory.uri.resolve('tasks.sqlite').toFilePath());
    await db.capture('Read 100%_draft');
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(580, 760);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Future<void> open() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Inbox(key: UniqueKey(), openStore: () async => db),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> navigate(String view) async {
      final destination = find.byKey(ValueKey('perspective-$view'));
      if (destination.evaluate().isEmpty)
        await tap(find.byTooltip('Navigation'));
      await tap(destination);
    }

    Finder field(String label) => find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == label,
    );
    await open();
    await tap(find.byTooltip('Flag Read 100%_draft'));
    await open();
    await navigate('Flagged');
    expect(find.byTooltip('Unflag Read 100%_draft'), findsOneWidget);
    await tap(find.byTooltip('Unflag Read 100%_draft'));
    expect(find.text('No matching tasks'), findsOneWidget);
    await tap(find.byTooltip('Undo'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(field('Search task names')).focusNode!.hasFocus,
      isTrue,
    );
    await tester.enterText(field('Search task names'), '%_');
    await tester.pumpAndSettle();
    await tap(find.byTooltip('Actions for Read 100%_draft'));
    await tap(find.text('Task details').last);
    await tester.enterText(field('Name'), 'Renamed');
    await settleInspector(tester);
    expect(find.widgetWithText(FilledButton, 'Save'), findsNothing);
    expect(find.text('No matching tasks'), findsOneWidget);
    expect(
      tester.widget<TextField>(field('Search task names')).controller!.text,
      '%_',
    );
    await tap(find.byTooltip('Undo'));
    await tap(find.byTooltip('Complete task'));
    await navigate('History');
    await tap(find.widgetWithText(ChoiceChip, 'Dropped'));
    expect(find.text('Read 100%_draft'), findsNothing);
    await tap(find.widgetWithText(ChoiceChip, 'Completed'));
    expect(find.text('Read 100%_draft'), findsOneWidget);
    expect(find.textContaining('Last modified'), findsOneWidget);
    expect(find.byTooltip('Complete task'), findsNothing);
    await tap(find.byTooltip('Undo'));
    expect(find.text('Read 100%_draft'), findsNothing);
    await navigate('Flagged');
    expect(find.text('Read 100%_draft'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('project editor, drop and keyboard redo', (tester) async {
    final directory = await Directory.systemTemp.createTemp('theflow-redo-');
    addTearDown(() => directory.delete(recursive: true));
    final db = InboxStore(directory.uri.resolve('tasks.sqlite').toFilePath());
    final project = await db.createProject('Kitchen');
    await db.capture('Wash dishes', project.id);
    await db.capture('Dry dishes', project.id);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 840);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(home: Inbox(openStore: () async => db)),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Finder field(String label) => find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == label,
    );
    await tap(find.byKey(const ValueKey('perspective-Projects')));
    await tap(find.byTooltip('Project settings'));
    await tester.enterText(field('Project name'), 'Evening');
    await tester.enterText(field('Due'), '2099-01-03 09:30');
    await tester.enterText(field('Deferred'), '2099-01-02 09:30');
    await tap(find.byTooltip('Back to tasks'));
    final saved = (await db.sidebar()).single.project!;
    expect(saved.name, 'Evening');
    expect(saved.deferred, '2099-01-02 09:30');
    expect(saved.due, '2099-01-03 09:30');
    expect(await db.planning('available'), isEmpty);
    await tap(find.byTooltip('Actions for Wash dishes'));
    await tap(find.text('Drop task'));
    expect((await db.history()).single.status, 'Dropped');
    await tap(find.byTooltip('Undo'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect((await db.history()).single.status, 'Dropped');
    await tap(find.byTooltip('Project settings'));
    await tap(find.text('Complete project…'));
    await tap(find.widgetWithText(FilledButton, 'Complete project'));
    expect(await db.sidebar(), isEmpty);
    await tap(find.byTooltip('Undo'));
    expect((await db.sidebar()).single.name, 'Evening');
    await tap(find.byTooltip('Redo'));
    expect(await db.sidebar(), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('rename in the list, cancel, delete and undo', (tester) async {
    final directory = await Directory.systemTemp.createTemp('theflow-inline-');
    addTearDown(() => directory.delete(recursive: true));
    final db = InboxStore(directory.uri.resolve('tasks.sqlite').toFilePath());
    await db.capture('Original');
    await tester.pumpWidget(
      MaterialApp(home: Inbox(openStore: () async => db)),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    final field = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'Task name',
    );
    await tap(find.text('Original'));
    expect(find.text('Task details'), findsNothing);
    await tester.enterText(field, 'Discard');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Original'), findsOneWidget);
    await tap(find.text('Original'));
    await tester.enterText(field, 'Changed');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect((await db.list()).single.name, 'Changed');
    await tap(find.byTooltip('Actions for Changed'));
    await tap(find.text('Delete task…'));
    await tap(find.text('Cancel'));
    expect((await db.list()).single.name, 'Changed');
    await tap(find.byTooltip('Actions for Changed'));
    await tap(find.text('Delete task…'));
    await tap(find.widgetWithText(FilledButton, 'Delete'));
    expect(await db.list(), isEmpty);
    await tap(find.byTooltip('Undo'));
    expect(find.text('Changed'), findsOneWidget);
  });

  testWidgets('tag rows leave space above subtask order', (tester) async {
    final dir = await Directory.systemTemp.createTemp('theflow-wrap-');
    addTearDown(() => dir.delete(recursive: true));
    final db = InboxStore(dir.uri.resolve('tasks.sqlite').toFilePath());
    await db.capture('Layout task');
    for (final tag in [
      'errand',
      'home',
      'phone',
      'waiting',
      'work calls',
      'weekend errands',
    ]) {
      await db.saveTag(null, tag);
    }
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1160, 820);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(home: Inbox(openStore: () async => db)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Actions for Layout task'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Task details'));
    await tester.pumpAndSettle();
    final chips = find.byType(FilterChip);
    await tester.ensureVisible(chips.last);
    await tester.pumpAndSettle();
    final first = tester.getRect(chips.first);
    final last = tester.getRect(chips.last);
    expect(last.top, greaterThanOrEqualTo(first.bottom + 8));
    final controls = find.byWidgetPredicate(
      (w) => w is InputDecorator && w.decoration.labelText == 'Subtask order',
    );
    expect(
      tester.getRect(controls).top,
      greaterThanOrEqualTo(last.bottom + 20),
    );
  });

  testWidgets('folders support drag, menu moves, undo, and reopening', (
    tester,
  ) async {
    final dir = await Directory.systemTemp.createTemp('theflow-folders-');
    addTearDown(() => dir.delete(recursive: true));
    final db = InboxStore(dir.uri.resolve('tasks.sqlite').toFilePath());
    await db.createProject('Wedding');
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1160, 840);
    await tester.binding.setSurfaceSize(const Size(1160, 840));
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    Future<void> open() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Inbox(key: UniqueKey(), openStore: () async => db),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder child) async {
      await tester.ensureVisible(child);
      await tester.pumpAndSettle();
      await tester.tap(child);
      await tester.pumpAndSettle();
    }

    Future<void> typeName(
      String label,
      String value, [
      String action = 'Create',
    ]) async {
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.labelText == label,
        ),
        value,
      );
      await tap(find.widgetWithText(FilledButton, action));
    }

    Future<SidebarEntry> entry(String name) async =>
        (await db.sidebar()).singleWhere((entry) => entry.name == name);
    Future<void> drag(String source, String key) async {
      final row = find.descendant(
        of: find.byType(WorkspaceSidebar),
        matching: find.text(source),
      );
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      final origin = tester.getCenter(row);
      final gesture = await tester.startGesture(
        origin,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(10, 20));
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(ValueKey(key), skipOffstage: false),
      );
      await tester.pumpAndSettle();
      final target = tester.getCenter(find.byKey(ValueKey(key)));
      await gesture.moveTo(target);
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await open();
    await tap(find.byKey(const ValueKey('perspective-Projects')));
    await tap(find.byTooltip('New folder'));
    await typeName('Folder name', 'Work');
    Finder iconInRow(String name, IconData icon) => find.descendant(
      of: find.widgetWithText(ListTile, name),
      matching: find.byIcon(icon),
    );
    expect(iconInRow('Work', Icons.folder_open_outlined), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Wedding'),
        matching: find.byTooltip('Parallel project'),
      ),
      findsOneWidget,
    );
    await tap(find.byTooltip('Organize Work'));
    await tap(find.text('New subfolder…'));
    await typeName('Folder name', 'Calendar');
    await tap(find.byTooltip('Organize Calendar'));
    await tap(find.text('Rename…'));
    await typeName('Folder name', 'Events', 'Rename');
    final events = await entry('Events');
    await drag('Wedding', 'sidebar-item-${events.id}');
    expect((await entry('Wedding')).path, 'Work / Events / Wedding');
    await tap(find.byTooltip('Organize Events'));
    await tap(find.text('New project here…'));
    await typeName('Project name', 'Budget');

    await tap(find.byTooltip('Organize Budget'));
    await tap(find.text('Move to top level'));
    expect((await entry('Budget')).parent, isNull);
    await tap(find.byTooltip('Undo'));
    expect((await entry('Budget')).parent, events.folder);
    await tap(find.byTooltip('Organize Work'));
    await tap(find.text('New project here…'));
    await typeName('Project name', 'Travel');
    final travel = await entry('Travel');
    await drag('Events', 'sidebar-after-${travel.id}');
    expect(
      (await db.sidebar())
          .where((item) => item.parent == travel.parent)
          .map((item) => item.name),
      ['Travel', 'Events'],
    );

    await drag('Events', 'sidebar-root-drop');
    expect((await entry('Wedding')).path, 'Events / Wedding');
    await tap(find.byTooltip('Undo'));
    expect((await entry('Wedding')).path, 'Work / Events / Wedding');

    final wedding = find.widgetWithText(ListTile, 'Wedding');
    Future<void> revealWedding() async {
      await tester.scrollUntilVisible(
        wedding,
        90,
        scrollable: find.descendant(
          of: find.byType(WorkspaceSidebar),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open();
    await tap(find.byKey(const ValueKey('perspective-Projects')));
    await revealWedding();
    expect(wedding.hitTestable(), findsOneWidget);
    await tap(find.byTooltip('Collapse Work'));
    expect(iconInRow('Work', Icons.folder_outlined), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Wedding'), findsNothing);
    await tap(find.byKey(const ValueKey('perspective-Inbox')));
    await tester.enterText(find.byType(TextField), 'Move me');
    await tap(find.text('Add'));
    await tap(find.byTooltip('Actions for Move me'));
    await tap(find.text('Move to project…'));
    await tap(find.text('Work / Events / Wedding'));
    expect(
      (await db.list((await entry('Wedding')).project!.id)).single.name,
      'Move me',
    );

    tester.view.physicalSize = const Size(580, 780);
    await tester.pumpAndSettle();
    await tap(find.byTooltip('Navigation'));
    await tap(find.byKey(const ValueKey('perspective-Projects')));
    await tap(find.byTooltip('Expand Work'));
    await revealWedding();
    await tap(wedding);
    expect(find.text('Move me'), findsOneWidget);
  });
}
