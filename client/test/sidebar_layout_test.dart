import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:theflow/inbox_store.dart';
import 'package:theflow/main.dart';
import 'package:theflow/workspace_sidebar.dart';

void main() {
  LiveTestWidgetsFlutterBinding();
  testWidgets('stacked navigation and resizable sidebar fit short windows', (
    tester,
  ) async {
    final directory = await Directory.systemTemp.createTemp('theflow-sidebar-');
    addTearDown(() => directory.delete(recursive: true));
    final store = InboxStore('${directory.path}/tasks.sqlite');
    await tester.binding.setSurfaceSize(const Size(1200, 760));

    await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
    await tester.pumpAndSettle();
    final rail = find.byType(PerspectiveRail);
    final sidebar = find.byType(WorkspaceSidebar);
    expect(sidebar, findsNothing);
    final railWidth = tester.getSize(rail).width;
    Finder inRail(Finder finder) => find.descendant(of: rail, matching: finder);
    Finder inSidebar(Finder finder) =>
        find.descendant(of: sidebar, matching: finder);
    final navigation = [
      for (final label in [
        'Inbox',
        'Projects',
        'Available',
        'Tags',
        'Forecast',
        'Flagged',
        'History',
        'Review',
      ])
        tester.getCenter(inRail(find.text(label))),
    ];
    for (var i = 1; i < navigation.length; i++) {
      expect(navigation[i].dx, navigation.first.dx);
      expect(navigation[i].dy, greaterThan(navigation[i - 1].dy));
    }
    final forecast = inRail(find.widgetWithText(ListTile, 'Forecast'));
    final forecastIcon = find.descendant(
      of: forecast,
      matching: find.byIcon(Icons.calendar_month_outlined),
    );
    final forecastLabel = inRail(find.text('Forecast'));
    expect(tester.getSize(forecastIcon).width, 28);
    expect(tester.widget<Text>(forecastLabel).style?.fontSize, 11);
    expect(
      tester.getBottomLeft(forecastIcon).dy,
      lessThan(tester.getTopLeft(forecastLabel).dy),
    );

    await tester.tap(find.byKey(const ValueKey('perspective-Projects')));
    await tester.pumpAndSettle();
    final divider = find.byType(SidebarDivider);
    final initialWidth = tester.getSize(sidebar).width;
    Future<void> dragDivider(double distance) async {
      await tester.drag(
        divider,
        Offset(distance, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
    }

    await dragDivider(300);
    final expandedWidth = tester.getSize(sidebar).width;
    expect(expandedWidth, greaterThan(initialWidth));
    expect(expandedWidth, lessThan(initialWidth + 300));
    expect(tester.getSize(rail).width, railWidth);

    await tester.binding.setSurfaceSize(const Size(640, 340));
    await tester.pumpAndSettle();
    expect(tester.getSize(sidebar).width, lessThan(expandedWidth));
    final newProject = inSidebar(find.byTooltip('New project'));
    await tester.scrollUntilVisible(
      newProject,
      100,
      scrollable: inSidebar(find.byType(Scrollable)),
    );
    await tester.pumpAndSettle();
    expect(newProject.hitTestable(), findsOneWidget);

    await tester.binding.setSurfaceSize(const Size(1200, 760));
    await tester.pumpAndSettle();
    expect(tester.getSize(sidebar).width, expandedWidth);
    await dragDivider(-300);
    expect(tester.getSize(sidebar).width, lessThan(initialWidth));
    await tester.tap(find.byKey(const ValueKey('perspective-Available')));
    await tester.pumpAndSettle();
    expect(sidebar, findsNothing);
    expect(divider, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
