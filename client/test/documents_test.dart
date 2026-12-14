import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:theflow/documents.dart';
import 'package:theflow/inbox_store.dart';
import 'package:theflow/main.dart';

void main() {
  LiveTestWidgetsFlutterBinding();

  testWidgets(
    'Copies survive changes to the original, moves, deletion and Undo',
    (tester) async {
      final dir = await Directory.systemTemp.createTemp('theflow-files-');
      addTearDown(() => dir.delete(recursive: true));
      final db = InboxStore('${dir.path}/tasks.sqlite');
      final project = await db.createProject('Garden');
      await db.capture('Order plants');
      final task = (await db.list()).single;
      final copies = TaskDocuments(db);
      final path = File('${dir.path}/Plan #1.DOCX');
      await path.writeAsString('v1');
      final one = await copies.attach(task.id, path);
      await path.writeAsString('v2');
      final two = await copies.attach(task.id, path);
      await path.delete();
      expect(await one.readAsString(), 'v1');
      expect(await two.readAsString(), 'v2');
      await expectLater(
        copies.attach(task.id, File('${dir.path}/wrong.txt')),
        throwsStateError,
      );
      await expectLater(copies.list('../escape'), throwsArgumentError);
      await db.move(task, project.id);
      await db.deleteTask(task.id);
      expect((await copies.list(null)).length, 2);
      await db.undo();
      final reopened = InboxStore(db.path);
      final restored = (await reopened.list(project.id)).single;
      expect((await TaskDocuments(reopened).list(restored.id)).length, 2);
    },
  );

  testWidgets(
    'Attach, preview a copy, find it in History and confirm removal',
    (tester) async {
      final dir = await Directory.systemTemp.createTemp('theflow-document-ui-');
      addTearDown(() => dir.delete(recursive: true));
      final db = InboxStore('${dir.path}/tasks.sqlite');
      await db.capture('Fill form');
      final task = (await db.list()).single;
      final source = await File(
        '${dir.path}/Form.pdf',
      ).writeAsString('%PDF-1.7');
      const channel = MethodChannel('theflow/documents');
      final messenger = tester.binding.defaultBinaryMessenger;
      final previews = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'pick') return source.path;
        previews.add(call);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(TheFlowApp(openDatabase: () async => db));
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.byTooltip('Actions for Fill form'));
      await tap(find.text('Task details'));
      await tap(find.text('Attach document'));
      await tap(find.text('Form.pdf'));
      expect(previews.single.method, 'preview');
      final preview = previews.single.arguments as String;
      expect(preview, (await TaskDocuments(db).list(task.id)).single.path);
      expect(preview, isNot(source.path));
      await tap(find.byTooltip('Back to tasks'));
      await tap(find.byTooltip('Complete Fill form'));
      await tap(find.byKey(const ValueKey('perspective-History')));
      await tap(find.text('Fill form'));
      expect(find.text('Form.pdf'), findsOneWidget);
      await tap(find.byTooltip('Remove attachment'));
      await tap(find.text('Cancel'));
      expect(await File(preview).exists(), isTrue);
      await tap(find.byTooltip('Remove attachment'));
      await tap(find.text('Remove'));
      expect(await File(preview).exists(), isFalse);
      expect(await source.exists(), isTrue);
    },
  );
}
