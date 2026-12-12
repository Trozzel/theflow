import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:theflow/inbox_store.dart';
import 'package:theflow/main.dart';
import 'package:theflow/planner_dates.dart';

void main() {
  LiveTestWidgetsFlutterBinding();

  testWidgets(
    'Forecast combines dated tasks and selected calendars in one agenda',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 850);
      await tester.binding.setSurfaceSize(const Size(1200, 850));
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final directory = await Directory.systemTemp.createTemp(
        'theflow-agenda-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = InboxStore('${directory.path}/tasks.sqlite');
      final today = DateTime.now();
      DateTime day(int offset, [int hour = 0]) =>
          DateTime(today.year, today.month, today.day + offset, hour);

      for (final (name, offset) in [
        ('Overdue task', -1),
        ('Task beyond a week', 16),
        ('Task next month', 45),
      ]) {
        await store.quickEntry(name, 1, calendarDate(day(offset)), '', {});
      }

      const calendar = MethodChannel('theflow/forecast_calendar');
      final messenger = tester.binding.defaultBinaryMessenger;
      var access = false;
      var prompts = 0;
      var selected = <String>[];
      final ranges = <(DateTime, DateTime)>[];
      messenger.setMockMethodCallHandler(calendar, (call) async {
        switch (call.method) {
          case 'connect':
            prompts++;
            access = true;
            continue settings;
          settings:
          case 'settings':
            return {
              'access': access ? 'allowed' : 'requestable',
              'selected': selected,
              'calendars': access
                  ? [
                      {
                        'id': 'home',
                        'name': 'Personal calendar',
                        'account': 'iCloud',
                      },
                      {
                        'id': 'work',
                        'name': 'Work calendar',
                        'account': 'Exchange',
                      },
                    ]
                  : [],
            };
          case 'select':
            selected = (call.arguments as List).cast<String>();
            return null;
          case 'events':
            final args = call.arguments as Map;
            final start = DateTime.fromMillisecondsSinceEpoch(
              args['start'] as int,
            );
            final end = DateTime.fromMillisecondsSinceEpoch(args['end'] as int);
            ranges.add((start, end));
            if (!access || selected.isEmpty) return null;
            return [
              for (final (id, label, title, offset, allDay) in [
                ('home', 'Personal calendar', 'Personal appointment', 12, true),
                ('home', 'Personal calendar', 'Later appointment', 41, false),
                ('work', 'Work calendar', 'Excluded appointment', 13, false),
              ])
                if (selected.contains(id) && day(offset).isBefore(end))
                  {
                    'title': title,
                    'calendar': label,
                    'start': day(
                      offset,
                      allDay ? 0 : 10,
                    ).millisecondsSinceEpoch,
                    'end': (allDay ? day(offset + 1) : day(offset, 11))
                        .millisecondsSinceEpoch,
                    'allDay': allDay,
                  },
            ];
          default:
            throw StateError(call.method);
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(calendar, null));
      await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('perspective-Forecast')));
      expect(find.byTooltip('Next week'), findsNothing);
      expect(find.text('Overdue'), findsOneWidget);
      expect(find.text('Task beyond a week'), findsOneWidget);
      expect(find.text('Task next month'), findsOneWidget);
      expect(prompts, 0);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.comma);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      expect(prompts, 0);
      await tap(find.text('Connect Calendar'));
      expect(prompts, 1);
      await tap(find.widgetWithText(CheckboxListTile, 'Personal calendar'));
      await tap(find.widgetWithText(FilledButton, 'Save'));
      expect(selected, ['home']);
      final personal = find.text('Personal appointment');
      expect(personal, findsOneWidget);
      expect(find.text('Personal calendar · All day'), findsOneWidget);
      expect(find.text('Excluded appointment'), findsNothing);
      expect(
        tester.getTopLeft(personal).dy,
        lessThan(tester.getTopLeft(find.text('Task beyond a week')).dy),
      );
      await tap(find.text('Load later dates'));
      expect(ranges.last.$2, day(60));
      expect(find.text('Later appointment'), findsOneWidget);
      expect(find.text('Task next month'), findsOneWidget);
    },
    variant: const TargetPlatformVariant({TargetPlatform.macOS}),
  );
}
