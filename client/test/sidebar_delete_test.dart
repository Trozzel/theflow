import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:theflow/inbox_store.dart';
import 'package:theflow/main.dart';

void main() {
  LiveTestWidgetsFlutterBinding();
  testWidgets('confirm sidebar deletion and undo the whole subtree', (
    tester,
  ) async {
    final dir = await Directory.systemTemp.createTemp('theflow-delete-');
    addTearDown(() => dir.delete(recursive: true));
    final store = InboxStore('${dir.path}/tasks.sqlite');
    await store.createFolder('Work', null);
    final folder = (await store.sidebar()).single.folder!;
    final project = await store.createProject('Garden', folder);
    await store.capture('Plant seeds', project.id);
    await tester.binding.setSurfaceSize(const Size(800, 760));
    await tester.pumpWidget(
      MaterialApp(home: Inbox(openStore: () async => store)),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.byKey(const ValueKey('perspective-Projects')));
    for (final (name, kind) in [('Garden', 'project'), ('Work', 'folder')]) {
      await tap(find.byTooltip('Organize $name'));
      await tap(find.text('Delete $kind…'));
      await tap(find.text('Cancel'));
      expect((await store.sidebar()).length, 2);
      await tap(find.byTooltip('Organize $name'));
      await tap(find.text('Delete $kind…'));
      await tap(find.widgetWithText(FilledButton, 'Delete $kind'));
      expect((await store.sidebar()).length, kind == 'project' ? 1 : 0);
      await tap(find.byTooltip('Undo'));
      final restored = (await store.sidebar()).singleWhere(
        (e) => e.project != null,
      );
      expect(
        (await store.list(restored.project!.id)).single.name,
        'Plant seeds',
      );
    }
  });
}
