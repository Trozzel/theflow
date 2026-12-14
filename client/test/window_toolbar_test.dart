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
        if (call.method == 'setDetailsState') return null;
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
      expect(find.byTooltip('Project settings'), findsNothing);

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

  testWidgets('title bar Details follows selection and toggles the inspector', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 820);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.binding.setSurfaceSize(const Size(1280, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final dir = await Directory.systemTemp.createTemp('theflow-details-');
    addTearDown(() => dir.delete(recursive: true));
    final store = InboxStore('${dir.path}/tasks.sqlite');
    final project = await store.createProject('Garden');
    await store.capture('Buy seeds', project.id);
    await store.capture('Water plants', project.id);
    const channel = MethodChannel('theflow/window_toolbar');
    final messenger = tester.binding.defaultBinaryMessenger;
    Map? details;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'configure') return true;
      if (call.method != 'setDetailsState') throw StateError(call.method);
      details = call.arguments as Map;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> toggle() async {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('toggleDetails')),
        null,
      );
      await tester.pumpAndSettle();
    }

    expect(details, {'enabled': false, 'open': false});
    await tap(find.byKey(const ValueKey('perspective-Projects')));
    expect(details, {'enabled': true, 'open': false});
    await toggle();
    expect(find.text('Project details'), findsOneWidget);
    expect(details, {'enabled': true, 'open': true});
    await toggle();
    expect(find.text('Project details'), findsNothing);

    await tap(find.text('Buy seeds'));
    expect(find.text('Task details'), findsNothing);
    expect(find.widgetWithText(TextField, 'Task name'), findsNothing);
    expect(
      tester
          .widget<ListTile>(find.widgetWithText(ListTile, 'Buy seeds'))
          .selected,
      isTrue,
    );
    await toggle();
    expect(find.text('Task details'), findsOneWidget);
    expect(details, {'enabled': true, 'open': true});

    await tap(find.text('Water plants'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    final name = find.widgetWithText(TextField, 'Name');
    expect(tester.widget<TextField>(name).controller!.text, 'Water plants');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(find.text('Task details'), findsNothing);
    expect(details, {'enabled': true, 'open': false});

    await tap(find.widgetWithText(ListTile, 'Garden'));
    await toggle();
    expect(find.text('Project details'), findsOneWidget);
    await tap(find.text('Buy seeds'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('Project details'), findsNothing);
    expect(tester.widget<TextField>(name).controller!.text, 'Buy seeds');
    await tap(find.byKey(const ValueKey('perspective-Tags')));
    expect(find.text('Task details'), findsNothing);
    await tap(find.byKey(const ValueKey('perspective-Projects')));
    expect(find.text('Project details'), findsOneWidget);
    expect(details, {'enabled': true, 'open': true});
    await toggle();
    await tap(find.byKey(const ValueKey('perspective-Tags')));
    await tap(find.byKey(const ValueKey('perspective-Projects')));
    expect(find.text('Project details'), findsNothing);
    await tester.tap(find.text('Water plants'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Water plants'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Task name'), findsOneWidget);
  });
}
