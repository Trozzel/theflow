import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:theflow/inbox_store.dart';
import 'package:theflow/main.dart';
import 'package:theflow/notes.dart';

void main() {
  LiveTestWidgetsFlutterBinding();

  testWidgets(
    'dropping an email adds a persistent link to task Notes',
    (tester) async {
      final directory = await Directory.systemTemp.createTemp('theflow-email-');
      addTearDown(() => directory.delete(recursive: true));
      await tester.binding.setSurfaceSize(const Size(900, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final path = '${directory.path}/tasks.sqlite';
      final store = InboxStore(path);
      await store.capture('Review email');
      final task = (await store.list()).single;
      await store.edit(task, task.name, '', '', notes: 'Check the invoice.');

      const drops = MethodChannel('theflow/note_drops');
      const links = MethodChannel('theflow/web_links');
      final messenger = tester.binding.defaultBinaryMessenger;
      final opened = <String>[];
      int? dropId;
      messenger.setMockMethodCallHandler(drops, (call) async {
        final data = call.arguments as Map;
        dropId = data['bounds'] == null ? null : data['id'] as int;
        return null;
      });
      messenger.setMockMethodCallHandler(links, (call) async {
        opened.add(call.arguments as String);
        return true;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(drops, null);
        messenger.setMockMethodCallHandler(links, null);
      });
      await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Actions for Review email'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Task details').last);
      await tester.pumpAndSettle();
      final note = find.widgetWithText(TextField, 'Notes');
      await tester.ensureVisible(note);
      await tester.pumpAndSettle();
      expect(dropId, isNotNull);

      const url = 'message:%3CInvoice.AB@Example.test%3E';
      const original = 'message://%3CInvoice.AB%40Example.test%3E';
      final drop = messenger.handlePlatformMessage(
        drops.name,
        drops.codec.encodeMethodCall(
          MethodCall('emailDropped', {
            'id': dropId,
            'urls': [original, url, 'message:', 'file:///tmp/invoice.eml'],
          }),
        ),
        null,
      );
      await tester.pumpAndSettle();
      await drop;
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      final expected = 'Check the invoice.\n$url';
      expect(tester.widget<TextField>(note).controller!.text, expected);
      expect((await InboxStore(path).list()).single.notes, expected);

      final button = find.widgetWithText(TextButton, 'Open email');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(opened, [url]);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.iOS,
    }),
  );

  for (final url in [
    'https://example.test/report_(draft)?v=2#reply',
    'obsidian://open?vault=MyVault&file=Personal%2FJob%20search%2FInterview',
  ]) {
    testWidgets(
      'note links open from the row preview and the editor for ${Uri.parse(url).scheme}',
      (tester) async {
        final directory = await Directory.systemTemp.createTemp(
          'theflow-links-',
        );
        addTearDown(() => directory.delete(recursive: true));
        await tester.binding.setSurfaceSize(const Size(900, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final store = InboxStore('${directory.path}/tasks.sqlite');
        await store.capture('Review estimate');
        final task = (await store.list()).single;
        final prose = 'Read ($url).';
        await store.edit(task, task.name, '', '', notes: prose);

        const channel = MethodChannel('theflow/web_links');
        final messenger = tester.binding.defaultBinaryMessenger;
        final opened = <String>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          expectSync(call.method, 'open');
          opened.add(call.arguments as String);
          return true;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
        await tester.pumpAndSettle();

        Future<void> tap(Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        await tester.tapOnText(
          find.textRange.ofSubstring(
            url,
            descendentOf: find.byType(NotePreview),
          ),
        );
        await tester.pumpAndSettle();
        expect(opened, [url]);
        expect(find.text('Task details'), findsNothing);

        await tap(find.byTooltip('Actions for Review estimate'));
        await tap(find.text('Task details').last);
        await tap(find.widgetWithText(TextButton, url));
        expect(opened, [url, url]);
        final note = find.widgetWithText(TextField, 'Notes');
        expect(tester.widget<TextField>(note).controller!.text, prose);

        const replacement = 'https://example.test/replacement';
        await tester.enterText(
          note,
          '$replacement\nfile:///tmp/local\nobsidian://new?name=Example',
        );
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(TextButton, 'file:///tmp/local'),
          findsNothing,
        );
        expect(
          find.widgetWithText(TextButton, 'obsidian://new?name=Example'),
          findsNothing,
        );
        await tap(find.widgetWithText(TextButton, replacement));
        expect(opened, [url, url, replacement]);
      },
    );
  }
  testWidgets('task rows show tags and autosaved notes through History', (
    tester,
  ) async {
    final directory = await Directory.systemTemp.createTemp('theflow-notes-');
    addTearDown(() => directory.delete(recursive: true));
    await tester.binding.setSurfaceSize(const Size(900, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final path = '${directory.path}/tasks.sqlite';
    final store = InboxStore(path);
    final project = await store.createProject('Garden');
    const tags = ['Front garden', 'Weekend errands', 'Planting supplies'];
    const taskNotes = '• Compare seed packets\n• Water the trays';
    const projectNotes = 'Keep the plan in the garden journal.';
    for (final name in tags) {
      await store.saveTag(null, name);
    }
    await store.quickEntry(
      'Plant seeds',
      project.id,
      '2000-06-06',
      '2000-06-05',
      (await store.tags()).keys.toSet(),
    );

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> open(InboxStore database) async {
      await tester.pumpWidget(
        TheFlowApp(key: UniqueKey(), openDatabase: () async => database),
      );
      await tester.pumpAndSettle();
      await tap(find.byKey(const ValueKey('perspective-Projects')));
    }

    final taskRow = find.widgetWithText(ListTile, 'Plant seeds');
    Finder inTaskRow(String text) =>
        find.descendant(of: taskRow, matching: find.text(text));
    final notes = find.widgetWithText(TextField, 'Notes');

    await open(store);
    final date = find.descendant(
      of: taskRow,
      matching: find.textContaining('Due '),
    );
    final title = inTaskRow('Plant seeds');
    final dateStyle = tester.widget<Text>(date).style!;
    final titleStyle = DefaultTextStyle.of(tester.element(title)).style;
    final colors = Theme.of(tester.element(date)).colorScheme;
    double distanceFromSurface(Color color) =>
        (color.computeLuminance() - colors.surface.computeLuminance()).abs();
    expect(dateStyle.fontSize, lessThan(titleStyle.fontSize!));
    expect(
      distanceFromSurface(dateStyle.color!),
      lessThan(distanceFromSurface(colors.onSurfaceVariant)),
    );
    for (final name in tags) {
      expect(inTaskRow(name), findsOneWidget);
    }
    await tap(find.byTooltip('Actions for Plant seeds'));
    await tap(find.text('Task details').last);
    await tester.enterText(notes, taskNotes);
    await tap(find.byTooltip('Back to tasks'));
    expect(inTaskRow(taskNotes), findsOneWidget);

    await tap(find.byTooltip('Project settings'));
    await tester.enterText(notes, projectNotes);
    await tap(find.byTooltip('Back to tasks'));
    expect(find.text(projectNotes), findsOneWidget);
    await tap(find.byTooltip('Undo'));
    expect(find.text(projectNotes), findsNothing);
    await tap(find.byTooltip('Redo'));
    expect(find.text(projectNotes), findsOneWidget);

    final reopened = InboxStore(path);
    await open(reopened);
    expect((await reopened.list(project.id)).single.notes, taskNotes);
    expect((await reopened.sidebar()).single.project!.notes, projectNotes);
    expect(inTaskRow(taskNotes), findsOneWidget);
    expect(find.text(projectNotes), findsOneWidget);
    await tap(find.byTooltip('Complete Plant seeds'));
    await tap(find.byKey(const ValueKey('perspective-History')));
    expect(inTaskRow(taskNotes), findsOneWidget);
    for (final name in tags) {
      expect(inTaskRow(name), findsOneWidget);
    }
  });

  testWidgets('Task Details creates a tag and moves an existing task', (
    tester,
  ) async {
    final directory = await Directory.systemTemp.createTemp('theflow-details-');
    addTearDown(() => directory.delete(recursive: true));
    await tester.binding.setSurfaceSize(const Size(900, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = InboxStore('${directory.path}/tasks.sqlite');
    await store.createFolder('Home', null);
    final home = (await store.sidebar()).single.folder!;
    final budget = await store.createProject('Budget', home);
    await store.capture('Compare prices');
    await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> openDetails() async {
      await tap(find.byTooltip('Actions for Compare prices'));
      await tap(find.text('Task details').last);
    }

    final project = find.widgetWithText(ListTile, 'Project');
    Finder currentProject(String label) =>
        find.descendant(of: project, matching: find.text(label));
    await openDetails();
    expect(currentProject('Inbox'), findsOneWidget);
    await tap(find.widgetWithText(TextButton, 'Add tag'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Tag name'),
      'Research',
    );
    await tap(find.widgetWithText(FilledButton, 'Add'));
    final tag = (await store.listTags()).single;
    expect(tag.name, 'Research');
    expect((await store.list()).single.tags, {tag.id});
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Research'))
          .selected,
      isTrue,
    );

    await tester.enterText(
      find.widgetWithText(TextField, 'Notes'),
      'Check the budget first',
    );
    await tap(find.byTooltip('Move to project'));
    await tap(find.widgetWithText(SimpleDialogOption, 'Home / Budget'));
    expect(find.text('Moved to Budget'), findsOneWidget);
    expect(await store.list(), isEmpty);
    final moved = (await store.list(budget.id)).single;
    expect(moved.notes, 'Check the budget first');
    expect(moved.tags, {tag.id});

    await tap(find.widgetWithText(ListTile, 'Budget'));
    await openDetails();
    expect(currentProject('Home / Budget'), findsOneWidget);
  });
}
