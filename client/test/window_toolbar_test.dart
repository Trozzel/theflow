import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:theflow/inbox_store.dart';
import 'package:theflow/main.dart';

void main() {
  LiveTestWidgetsFlutterBinding();
  testWidgets(
    'Mac title bar captures to Inbox, opens search, and tracks appearance',
    (tester) async {
      final dir = await Directory.systemTemp.createTemp('theflow-toolbar-');
      addTearDown(() => dir.delete(recursive: true));
      final store = InboxStore('${dir.path}/tasks.sqlite');
      await store.setAppearance('light');
      final project = await store.createProject('Garden');
      const channel = MethodChannel('theflow/window_toolbar');
      final messenger = tester.binding.defaultBinaryMessenger;
      final modes = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'configure') throw StateError(call.method);
        modes.add(call.arguments as String);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
      await tester.pumpAndSettle();
      expect(modes, ['light']);
      expect(find.text('TheFlow'), findsNothing);
      expect(find.text('New Task'), findsNothing);
      expect(find.widgetWithText(ListTile, 'Search'), findsNothing);
      expect(find.byTooltip('Appearance'), findsNothing);
      Future<void> invoke(String name, [String? value]) async {
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(name, value)),
          null,
        );
        await tester.pumpAndSettle();
      }

      await tester.tap(find.byKey(const ValueKey('perspective-Projects')));
      await tester.pumpAndSettle();
      final create = messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('newTask')),
        null,
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DropdownButton<int>>(find.byType(DropdownButton<int>))
            .value,
        Project.inbox.id,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Task name'),
        'Buy stamps',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Create'));
      await tester.pumpAndSettle();
      expect(find.text('Quick Entry'), findsNothing);
      await create;
      expect((await store.list()).single.name, 'Buy stamps');
      expect(await store.list(project.id), isEmpty);
      expect(find.byTooltip('Project settings'), findsOneWidget);

      await invoke('search');
      expect(
        tester
            .widget<TextField>(
              find.widgetWithText(TextField, 'Search task names'),
            )
            .focusNode!
            .hasFocus,
        isTrue,
      );
      await invoke('selectAppearance', 'dark');
      expect(modes, ['light', 'dark']);
      expect(await store.appearance(), 'dark');
      expect(
        Theme.of(tester.element(find.byType(Scaffold))).brightness,
        Brightness.dark,
      );
    },
  );
}
