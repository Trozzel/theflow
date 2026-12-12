import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:theflow/inbox_store.dart';
import 'package:theflow/main.dart';

void main() {
  LiveTestWidgetsFlutterBinding();

  testWidgets('date shortcuts use field defaults and dim future tasks', (
    tester,
  ) async {
    final directory = await Directory.systemTemp.createTemp('theflow-dates-');
    addTearDown(() => directory.delete(recursive: true));
    final store = InboxStore('${directory.path}/tasks.sqlite');
    await store.capture('Start now');
    await store.quickEntry('Already available', 1, '', '2000-01-01', {});
    const zone = MethodChannel('theflow/device_timezone');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(zone, (_) async => 'UTC');
    addTearDown(() => messenger.setMockMethodCallHandler(zone, null));
    await tester.binding.setSurfaceSize(const Size(900, 760));
    await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
    await tester.pumpAndSettle();

    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('Quick Entry (⌘N)'));
    final due = find.widgetWithText(TextField, 'Due');
    final deferred = find.widgetWithText(TextField, 'Deferred');

    await tap(find.byTooltip('Choose due time'));
    expect(
      tester
          .widget<TimePickerDialog>(find.byType(TimePickerDialog))
          .initialTime,
      const TimeOfDay(hour: 16, minute: 30),
    );
    await tap(
      find.descendant(
        of: find.byType(TimePickerDialog),
        matching: find.text('Cancel'),
      ),
    );
    await tap(find.byTooltip('Choose deferred time'));
    expect(
      tester
          .widget<TimePickerDialog>(find.byType(TimePickerDialog))
          .initialTime,
      const TimeOfDay(hour: 6, minute: 0),
    );
    await tap(
      find.descendant(
        of: find.byType(TimePickerDialog),
        matching: find.text('Cancel'),
      ),
    );

    await tester.enterText(
      find.widgetWithText(TextField, 'Task name'),
      'Later',
    );
    await tester.enterText(due, 'next week at 4pm');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(due).controller!.text, endsWith('16:00'));
    await tester.enterText(deferred, 'tomorrow');
    await tester.pumpAndSettle();
    await tap(find.widgetWithText(FilledButton, 'Create'));

    final saved = (await store.list()).singleWhere(
      (task) => task.name == 'Later',
    );
    expect(saved.due, endsWith('16:00'));
    expect(saved.deferred, endsWith('06:00'));

    double rowOpacity(String name) {
      final row = find.ancestor(
        of: find.text(name),
        matching: find.byType(Opacity),
      );
      return tester.widget<Opacity>(row.first).opacity;
    }

    expect(rowOpacity('Later'), lessThan(1));
    expect(rowOpacity('Start now'), 1);
    expect(rowOpacity('Already available'), 1);
    await tap(find.byTooltip('Actions for Later'));
    await tap(find.text('Task details').last);
    expect(find.widgetWithText(TextField, 'Deferred'), findsOneWidget);
  });
}
