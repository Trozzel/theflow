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
    expect(find.text('File in project'), findsOneWidget);
    expect(tester.getTopLeft(sidebar).dx, tester.getTopRight(rail).dx);
    expect(
      tester.getTopRight(sidebar).dx,
      lessThan(tester.getCenter(find.text('Inbox is clear')).dx),
    );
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

  testWidgets('Inbox task drops onto a nested project and can be undone', (
    tester,
  ) async {
    final directory = await Directory.systemTemp.createTemp(
      'theflow-inbox-drop-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final store = InboxStore('${directory.path}/tasks.sqlite');
    await store.createFolder('Work', null);
    final work = (await store.sidebar()).single.folder!;
    await store.createFolder('Planning', work);
    final planning = (await store.sidebar())
        .singleWhere((entry) => entry.name == 'Planning')
        .folder!;
    final project = await store.createProject('Garden', planning);
    await store.capture('Prepare soil', project.id);
    await store.capture('Plan beds');
    final parent = (await store.list()).single;
    await store.capture('Measure the patio', Project.inbox.id, parent.key);
    await store.capture('File receipt');

    await tester.binding.setSurfaceSize(const Size(820, 690));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    final projectTarget = find.byKey(
      ValueKey('inbox-project-drop-${project.id}'),
    );
    final parentRow = find.widgetWithText(ListTile, 'Plan beds');
    final receiptRow = find.widgetWithText(ListTile, 'File receipt');
    final reorderHandle = find.descendant(
      of: receiptRow,
      matching: find.byIcon(Icons.drag_indicator),
    );
    await tester.drag(
      reorderHandle,
      Offset(
        0,
        tester.getCenter(parentRow).dy - tester.getCenter(receiptRow).dy - 16,
      ),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect((await store.list()).first.name, 'File receipt');

    await tap(find.text('Work'));
    expect(projectTarget, findsNothing);
    await tap(find.text('Work'));
    expect(projectTarget, findsOneWidget);

    final drag = await tester.startGesture(
      tester.getCenter(find.text('Plan beds')),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(-35, 0));
    await tester.pump();
    await drag.moveTo(tester.getCenter(projectTarget));
    await tester.pump();
    final highlighted = find.descendant(
      of: projectTarget,
      matching: find.byType(ListTile),
    );
    expect(tester.widget<ListTile>(highlighted).tileColor, isNotNull);
    await drag.up();
    await tester.pumpAndSettle();

    expect(find.text('File in project'), findsOneWidget);
    expect(parentRow, findsNothing);
    expect((await store.list()).single.name, 'File receipt');
    final moved = await store.list(project.id);
    final movedParent = moved.singleWhere((task) => task.id == parent.id);
    expect(movedParent.position, 1);
    expect(
      moved.singleWhere((task) => task.name == 'Measure the patio').parent,
      movedParent.key,
    );

    await tap(find.byTooltip('Undo'));
    expect(parentRow, findsOneWidget);
    expect((await store.list(project.id)).single.name, 'Prepare soil');
    expect((await store.list()).length, 3);

    await tester.binding.setSurfaceSize(const Size(590, 690));
    await tester.pumpAndSettle();
    expect(projectTarget, findsNothing);
    expect(parentRow, findsOneWidget);
  });
}
