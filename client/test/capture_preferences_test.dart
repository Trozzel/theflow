import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:theflow/inbox_store.dart';
import 'package:theflow/main.dart';

void main() {
  LiveTestWidgetsFlutterBinding();
  testWidgets('Capture suggests an initial capital and leaves tags alone', (
    tester,
  ) async {
    final dir = await Directory.systemTemp.createTemp('theflow-case-');
    addTearDown(() => dir.delete(recursive: true));
    final store = InboxStore('${dir.path}/tasks.sqlite');
    await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
    await tester.pumpAndSettle();
    final capture = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == 'New task',
    );
    expect(
      tester.widget<TextField>(capture).textCapitalization,
      TextCapitalization.sentences,
    );
    await tester.enterText(capture, 'b');
    expect(tester.widget<TextField>(capture).controller!.text, 'B');
    await tester.enterText(capture, '');
    await tester.enterText(capture, 'email Alex #work');
    expect(
      tester.widget<TextField>(capture).controller!.text,
      'email Alex #work',
    );
    await tester.tap(find.byKey(const ValueKey('perspective-Tags')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New tag'));
    await tester.pumpAndSettle();
    final tag = find.widgetWithText(TextField, 'Name');
    expect(
      tester.widget<TextField>(tag).textCapitalization,
      TextCapitalization.none,
    );
    await tester.enterText(tag, 'b');
    expect(tester.widget<TextField>(tag).controller!.text, 'b');
  }, variant: const TargetPlatformVariant({TargetPlatform.macOS}));
  testWidgets('Enter starts a task in Inbox and the current project', (
    tester,
  ) async {
    final dir = await Directory.systemTemp.createTemp('theflow-enter-');
    addTearDown(() => dir.delete(recursive: true));
    final store = InboxStore('${dir.path}/tasks.sqlite');
    final project = await store.createProject('Garden');
    await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
    await tester.pumpAndSettle();

    final capture = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.hintText == 'New task',
    );
    bool captureHasFocus() =>
        tester.widget<TextField>(capture).focusNode!.hasFocus;

    Future<void> submit(String title) async {
      await tester.enterText(capture, title);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    expect(captureHasFocus(), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(captureHasFocus(), isTrue);
    expect(await store.list(), isEmpty);
    await submit('Buy stamps');
    expect((await store.list()).single.name, 'Buy stamps');

    await tester.tap(find.byKey(const ValueKey('perspective-Projects')));
    await tester.pumpAndSettle();
    expect(captureHasFocus(), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    await tester.pumpAndSettle();
    expect(captureHasFocus(), isTrue);
    await submit('Water plants');
    expect((await store.list(project.id)).single.name, 'Water plants');
    expect((await store.list()).single.name, 'Buy stamps');

    await tester.tap(find.text('Water plants'));
    await tester.pumpAndSettle();
    final rename = find.widgetWithText(TextField, 'Task name');
    await tester.enterText(rename, 'Water the garden');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(captureHasFocus(), isFalse);
    if (rename.evaluate().isNotEmpty) {
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }
    expect((await store.list(project.id)).single.name, 'Water the garden');

    await tester.tap(find.byKey(const ValueKey('perspective-Available')));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(capture, findsNothing);
    expect(find.text('Quick Entry'), findsNothing);
  });

  testWidgets(
    'both capture fields support shortcuts, explicit creation and literal text',
    (t) async {
      final dir = await Directory.systemTemp.createTemp('theflow-tokens-');
      addTearDown(() => dir.delete(recursive: true));
      final store = InboxStore('${dir.path}/tasks.sqlite');
      await store.saveTag(null, 'errands');
      final project = await store.createProject('Kitchen garden');
      await t.pumpWidget(TheFlowApp(openDatabase: () async => store));
      await t.pumpAndSettle();
      final inline = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'New task',
      );
      await t.enterText(
        inline,
        'Email a@b.org #unknown #errands @Kitchen garden',
      );
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      final first = (await store.list(project.id)).single;
      expect(first.name, 'Email a@b.org #unknown');
      expect(first.tags, contains((await store.listTags()).single.id));
      await t.tap(find.byTooltip('Quick Entry (⌘N)'));
      await t.pumpAndSettle();
      final quick = find.widgetWithText(TextField, 'Task name');
      await t.enterText(quick, 'Order pots @Kit');
      await t.pumpAndSettle();
      expect(find.text('@Kitchen garden'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      await t.enterText(quick, 'Order pots #plants');
      await t.pumpAndSettle();
      await t.tap(find.text('Create tag “plants”'));
      await t.pumpAndSettle();
      expect((await store.listTags()).length, 1);
      await t.enterText(
        find.widgetWithText(TextFormField, 'Notes'),
        'Match the pots already on the deck.',
      );
      expect((await store.list(project.id)).length, 1);
      await t.tap(find.text('Create'));
      await t.pumpAndSettle();
      final task = (await store.list(project.id)).last;
      expect(task.name, 'Order pots');
      expect(task.notes, 'Match the pots already on the deck.');
      expect((await store.listTags()).length, 2);
      await store.undo();
      expect((await store.listTags()).length, 1);
      expect((await store.list(project.id)).length, 1);
    },
  );

  testWidgets(
    'add dates and notes from the project capture field before creating it',
    (tester) async {
      final dir = await Directory.systemTemp.createTemp(
        'theflow-schedule-capture-',
      );
      addTearDown(() => dir.delete(recursive: true));
      final store = InboxStore('${dir.path}/tasks.sqlite');
      final project = await store.createProject('Garden');
      await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('perspective-Projects')));
      final inline = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.hintText == 'New task',
      );
      await tester.enterText(inline, 'Order seedlings');
      await tap(find.byTooltip('Notes and scheduling'));
      expect(find.text('New task details'), findsOneWidget);
      expect(find.text('Order seedlings'), findsWidgets);
      expect(
        tester
            .widget<DropdownButton<int>>(find.byType(DropdownButton<int>))
            .value,
        project.id,
      );
      expect(await store.list(project.id), isEmpty);
      await tester.enterText(
        find.widgetWithText(TextField, 'Due'),
        '2099-02-01 @ 4pm',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Deferred'),
        '2099-01-30 09:00',
      );
      const notes = 'Check the nursery.\nhttps://example.test/seedlings';
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Notes'),
        notes,
      );
      expect(await store.list(project.id), isEmpty);
      await tap(find.widgetWithText(FilledButton, 'Create'));
      final task = (await store.list(project.id)).single;
      expect(task.name, 'Order seedlings');
      expect(task.due, '2099-02-01 16:00');
      expect(task.deferred, '2099-01-30 09:00');
      expect(task.notes, notes);
      expect(tester.widget<TextField>(inline).controller!.text, isEmpty);
      expect(await store.list(), isEmpty);
    },
  );

  testWidgets('editing task names adds existing and newly created hashtags', (
    tester,
  ) async {
    final dir = await Directory.systemTemp.createTemp('theflow-edit-hashtags-');
    addTearDown(() => dir.delete(recursive: true));
    final store = InboxStore('${dir.path}/tasks.sqlite');
    await store.saveTag(null, 'Keep');
    await store.saveTag(null, 'Research');
    final initial = await store.tags();
    final keep = initial.entries.firstWhere((tag) => tag.value == 'Keep').key;
    final research = initial.entries
        .firstWhere((tag) => tag.value == 'Research')
        .key;
    await store.quickEntry('Compare prices', Project.inbox.id, '', '', {keep});
    await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Compare prices'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Task name'),
      'Compare offers #Research #Tuesday',
    );
    await tester.pumpAndSettle();
    await tap(find.text('Create tag “Tuesday”'));
    await tap(find.byTooltip('Save name'));
    final edited = (await store.list()).single;
    expect(edited.name, 'Compare offers');
    expect(edited.tags, containsAll([keep, research]));
    expect(edited.tags.length, 3);
    await tap(find.byTooltip('Undo'));
    expect((await store.list()).single.tags, {keep});
    expect(await store.tags(), initial);

    await tap(find.byTooltip('Actions for Compare prices'));
    await tap(find.text('Task details').last);
    await tester.enterText(
      find.widgetWithText(TextField, 'Name'),
      'Compare prices #Research #Weekday',
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    final task = (await store.list()).single;
    expect(task.name, 'Compare prices');
    expect(task.tags, containsAll([keep, research]));
    expect(task.tags.length, 3);
    expect((await store.tags()).values, contains('Weekday'));
  });

  testWidgets(
    'appearance persists and command I toggles the project and task inspector',
    (t) async {
      final dir = await Directory.systemTemp.createTemp('theflow-appearance-');
      addTearDown(() => dir.delete(recursive: true));
      final store = InboxStore('${dir.path}/tasks.sqlite');
      final project = await store.createProject('Garden');
      await store.capture('Water plants', project.id);
      await t.binding.setSurfaceSize(const Size(800, 760));
      Future<void> open() async {
        await t.pumpWidget(
          TheFlowApp(key: UniqueKey(), openDatabase: () async => store),
        );
        await t.pumpAndSettle();
      }

      Future<void> inspect() async {
        await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await t.sendKeyEvent(LogicalKeyboardKey.keyI);
        await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await t.pumpAndSettle();
      }

      await open();
      expect(
        t.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.system,
      );
      await t.tap(find.text('Appearance'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(CheckedPopupMenuItem<ThemeMode>, 'Dark'));
      await t.pumpAndSettle();
      expect(await store.appearance(), 'dark');
      await open();
      expect(
        Theme.of(t.element(find.byType(Scaffold))).brightness,
        Brightness.dark,
      );
      await t.tap(find.byKey(const ValueKey('perspective-Projects')));
      await t.pumpAndSettle();
      await inspect();
      expect(find.text('Project details'), findsOneWidget);
      await inspect();
      expect(find.text('Project details'), findsNothing);
      await t.tap(find.byTooltip('Actions for Water plants'));
      await t.pumpAndSettle();
      await t.tap(find.text('Task details'));
      await t.pumpAndSettle();
      await inspect();
      expect(find.text('Task details'), findsNothing);
      await inspect();
      expect(find.text('Task details'), findsOneWidget);
    },
  );
}
