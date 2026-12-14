import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:theflow/inbox_store.dart';
import 'package:theflow/main.dart';
import 'package:theflow/reminders.dart';

void main() {
  LiveTestWidgetsFlutterBinding();
  const channel = MethodChannel('theflow/reminders');
  const zone = MethodChannel('theflow/device_timezone');

  testWidgets(
    'Reminder dates follow the database across edits, completion, Undo and drop',
    (tester) async {
      final dir = await Directory.systemTemp.createTemp(
        'theflow-notifications-',
      );
      addTearDown(() => dir.delete(recursive: true));
      final store = InboxStore('${dir.path}/tasks.sqlite');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(zone, (_) async => 'UTC');
      var options = <String, Object>{
        'minutes': 15,
        'due': true,
        'deferred': true,
      };
      List alerts = [];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'settings') return options;
        expect(call.method, 'replace');
        alerts = call.arguments as List;
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        messenger.setMockMethodCallHandler(zone, null);
      });
      final scheduler = ReminderScheduler(() => fail('schedule failed'));
      addTearDown(scheduler.dispose);
      await store.quickEntry('Earlier', 1, '2020-01-01 10:00', '', {});
      await store.quickEntry(
        'Buy seeds',
        1,
        '2090-05-06 10:00',
        '2090-05-05 08:00',
        {},
      );
      await scheduler.refresh(store);
      expect(alerts.map((a) => a['label']), [
        'Defer date reached',
        'Due in 15 minutes',
        'Due now',
      ]);
      expect(
        alerts.last['fire'],
        DateTime.utc(2090, 5, 6, 10).millisecondsSinceEpoch ~/ 1000,
      );
      expect(alerts.last['fire'] - alerts[1]['fire'], 900);
      final id = alerts.last['id'];
      final task = (await store.list()).last;
      await store.edit(task, 'Order seeds', '2090-05-07 10:00', '');
      await scheduler.refresh(store);
      expect(alerts.length, 2);
      expect(alerts.last['id'], id);
      expect(alerts.last['name'], 'Order seeds');
      await store.complete(task.id);
      await scheduler.refresh(store);
      expect(alerts, isEmpty);
      await store.undo();
      options = {'due': true};
      await scheduler.refresh(store);
      expect(alerts.single['id'], id);
      await store.dropTask(task.id);
      await scheduler.refresh(store);
      expect(alerts, isEmpty);
      await store.undo();
      options = {};
      await scheduler.refresh(store);
      expect(alerts, isEmpty);
    },
  );

  testWidgets(
    'Notifications are opt-in and permission denial leaves Settings open',
    (tester) async {
      final dir = await Directory.systemTemp.createTemp(
        'theflow-alert-settings-',
      );
      addTearDown(() => dir.delete(recursive: true));
      final store = InboxStore('${dir.path}/tasks.sqlite');
      final messenger = tester.binding.defaultBinaryMessenger;
      bool allowed = false;
      Map saved = {};
      int requests = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'settings') return saved;
        if (call.method == 'save') {
          requests++;
          if (allowed) saved = call.arguments as Map;
          return allowed;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.comma);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      expect(requests, 0);
      await tap(find.text('At due time'));
      await tap(find.text('Notification sound'));
      await tap(find.widgetWithText(FilledButton, 'Save'));
      expect(
        find.textContaining('Allow notifications for TheFlow'),
        findsOneWidget,
      );
      allowed = true;
      await tap(find.widgetWithText(FilledButton, 'Save'));
      expect(saved, {
        'due': true,
        'minutes': 0,
        'deferred': false,
        'sound': false,
      });
      expect(find.text('At due time'), findsNothing);
    },
  );
}
