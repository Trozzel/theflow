import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:theflow/inbox_store.dart';
import 'package:theflow/main.dart';
import 'package:theflow/settings.dart';

void main() {
  LiveTestWidgetsFlutterBinding();

  testWidgets(
    'Sync opens from phone Settings and rejects a plaintext address',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final dir = await Directory.systemTemp.createTemp(
        'theflow-sync-settings-',
      );
      addTearDown(() => dir.delete(recursive: true));
      final store = InboxStore('${dir.path}/tasks.sqlite');
      await store.capture('Existing task');
      await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.byTooltip('Navigation'));
      await tap(find.byTooltip('Settings (⌘,)'));
      await tap(find.widgetWithText(OutlinedButton, 'Sync'));
      expect(find.text('1 local change to send'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'HTTPS server address'),
        'http://example.test',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Access token'),
        'fixture-token',
      );
      await tap(find.text('Sync now'));
      expect(
        find.text('Enter the sync server’s HTTPS address.'),
        findsOneWidget,
      );
      expect((await store.syncStatus()).serverUrl, isNull);
      expect((await store.list()).single.name, 'Existing task');
      await tap(find.widgetWithText(TextButton, 'Close'));
      expect(find.byType(SettingsDialog), findsOneWidget);
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS}),
  );

  testWidgets('Mac Settings saves date defaults, locale and text size', (
    tester,
  ) async {
    final dir = await Directory.systemTemp.createTemp('theflow-settings-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/tasks.sqlite';
    final store = InboxStore(path);
    const toolbar = MethodChannel('theflow/window_toolbar');
    const zone = MethodChannel('theflow/device_timezone');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(toolbar, (_) async => true);
    messenger.setMockMethodCallHandler(zone, (_) async => 'UTC');
    addTearDown(() {
      messenger.setMockMethodCallHandler(toolbar, null);
      messenger.setMockMethodCallHandler(zone, null);
    });
    final platform = tester.binding.platformDispatcher;
    platform.alwaysUse24HourFormatTestValue = true;
    addTearDown(platform.clearAlwaysUse24HourTestValue);
    await tester.binding.setSurfaceSize(const Size(900, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await store.quickEntry('Existing task', 1, '2028-02-13', '', {});
    await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> changeTime(String label, String hour, String minute) async {
      await tap(
        find.descendant(
          of: find.widgetWithText(ListTile, label),
          matching: find.byType(OutlinedButton),
        ),
      );
      final picker = find.byType(TimePickerDialog);
      final fields = find.descendant(
        of: picker,
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.first, hour);
      await tester.enterText(fields.last, minute);
      await tap(find.descendant(of: picker, matching: find.text('OK')));
    }

    final settings = messenger.handlePlatformMessage(
      toolbar.name,
      toolbar.codec.encodeMethodCall(const MethodCall('settings')),
      null,
    );
    await tester.pumpAndSettle();
    expect(find.byType(SettingsDialog), findsOneWidget);
    await changeTime('Default due time', '09', '15');
    await changeTime('Default deferred time', '07', '45');
    await tap(find.byType(DropdownButtonFormField<String>));
    await tap(find.text('English (United Kingdom)').last);
    await tap(find.byType(DropdownButtonFormField<int>));
    await tap(find.text('Extra large (130%)').last);
    await tap(
      find.widgetWithText(SwitchListTile, 'Enter creates the next task'),
    );
    await tap(find.widgetWithText(FilledButton, 'Save'));
    expect(find.byType(SettingsDialog), findsNothing);
    await settings;

    expect(
      await store.normalizeDate(PlannerDateKind.due, 'tomorrow'),
      endsWith('09:15'),
    );
    expect(
      await store.normalizeDate(PlannerDateKind.deferred, 'today'),
      endsWith('07:45'),
    );
    expect(
      await store.normalizeDate(PlannerDateKind.due, 'tonight'),
      endsWith('20:00'),
    );
    expect(
      await store.normalizeDate(PlannerDateKind.due, 'tomorrow 11:00'),
      endsWith('11:00'),
    );
    await store.quickEntry('New task', 1, '2028-02-14', '2028-02-13', {});

    final reopened = InboxStore(path);
    expect((await reopened.preferences()).toJson(), {
      'locale': 'en-GB',
      'due_minutes': 555,
      'deferred_minutes': 465,
      'text_size': 130,
      'enter_creates_next': true,
    });
    final tasks = await reopened.list();
    expect(tasks.first.due, '2028-02-13 16:30');
    expect(tasks.last.due, '2028-02-14 09:15');
    expect(tasks.last.deferred, '2028-02-13 07:45');

    await tester.pumpWidget(
      TheFlowApp(key: UniqueKey(), openDatabase: () async => reopened),
    );
    await tester.pumpAndSettle();
    final task = tester.element(find.text('Existing task'));
    expect(Localizations.localeOf(task), const Locale('en', 'GB'));
    expect(MediaQuery.textScalerOf(task).scale(10), 13);
    expect(find.textContaining('Due 13/02/2028 16:30'), findsOneWidget);
    expect(find.textContaining('Due 14/02/2028 09:15'), findsOneWidget);

    final capture = find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.hintText == 'New task',
    );
    bool focused() => tester.widget<TextField>(capture).focusNode!.hasFocus;
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(focused(), isTrue);
    for (final name in ['First keyboard task', 'Second keyboard task']) {
      await tester.enterText(capture, name);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(focused(), isTrue);
      expect(tester.widget<TextField>(capture).controller!.text, isEmpty);
    }
    expect(
      (await reopened.list()).map((task) => task.name),
      containsAll(['First keyboard task', 'Second keyboard task']),
    );
  });
}
