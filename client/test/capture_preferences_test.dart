import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:theflow/inbox_store.dart';
import 'package:theflow/main.dart';

void main() {
  LiveTestWidgetsFlutterBinding();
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
      await t.tap(find.text('Create'));
      await t.pumpAndSettle();
      expect((await store.list(project.id)).last.name, 'Order pots');
      expect((await store.listTags()).length, 2);
      await store.undo();
      expect((await store.listTags()).length, 1);
      expect((await store.list(project.id)).length, 1);
    },
  );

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
