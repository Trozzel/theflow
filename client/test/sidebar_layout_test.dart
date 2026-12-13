import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:theflow/inbox_store.dart';
import 'package:theflow/main.dart';
import 'package:theflow/screen_heading.dart';
import 'package:theflow/workspace_sidebar.dart';

void main() {
  LiveTestWidgetsFlutterBinding();
  testWidgets('iPad keeps the list and edit together across window changes', (
    tester,
  ) async {
    final directory = await Directory.systemTemp.createTemp('theflow-ipad-');
    addTearDown(() => directory.delete(recursive: true));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = InboxStore('${directory.path}/tasks.sqlite');
    await store.createProject('Summer');
    await store.capture('Plan trip');
    await store.capture('Buy tickets');
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    Future<void> resize(double width, double height) async {
      tester.view.physicalSize = Size(width, height);
      await tester.binding.setSurfaceSize(Size(width, height));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await resize(1180, 820);
    await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
    await tester.pumpAndSettle();
    final sidebar = find.text('File in project');
    final list = find.text('Buy tickets');
    final details = find.text('Task details');
    await tap(find.byTooltip('Hide sidebar'));
    expect(sidebar, findsNothing);
    await tap(find.byTooltip('Show sidebar'));
    await tap(find.text('Plan trip'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(tester.getCenter(sidebar).dx, lessThan(tester.getCenter(list).dx));
    expect(tester.getCenter(list).dx, lessThan(tester.getCenter(details).dx));

    await resize(768, 1024);
    expect(sidebar, findsNothing);
    expect(find.byTooltip('Navigation'), findsOneWidget);
    expect(tester.getCenter(list).dx, lessThan(tester.getCenter(details).dx));
    final name = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'Name',
    );
    await tester.enterText(name, 'Plan summer trip');
    await resize(430, 820);
    expect(list, findsNothing);
    expect(details, findsOneWidget);
    await resize(1024, 768);
    expect(sidebar, findsOneWidget);
    expect(tester.widget<TextField>(name).controller!.text, 'Plan summer trip');
    await tap(find.byTooltip('Back to tasks'));
    expect(find.text('Plan summer trip'), findsOneWidget);
    expect(list, findsOneWidget);
    await tap(find.byKey(const ValueKey('perspective-Projects')));
    await tap(find.widgetWithText(ListTile, 'Summer'));
    await resize(820, 1180);
    await tap(find.byTooltip('Project settings'));
    expect(find.text('Project details'), findsOneWidget);
    expect(find.text('No active tasks'), findsOneWidget);
    await tap(find.byTooltip('Back to tasks'));
    expect(find.byType(WorkspaceSidebar), findsOneWidget);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('iPhone headings make room for titles and larger text', (
    tester,
  ) async {
    final directory = await Directory.systemTemp.createTemp('theflow-heading-');
    addTearDown(() => directory.delete(recursive: true));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = InboxStore('${directory.path}/tasks.sqlite');
    await store.setPreferences(const AppPreferences(textSize: 130));
    const projectName = 'Planning a camping trip';
    final project = await store.createProject(projectName);
    await store.capture('Pack the tent', project.id);
    await tester.binding.setSurfaceSize(const Size(320, 568));
    await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
    await tester.pumpAndSettle();

    final header = find.byType(ScreenHeading);
    Finder title(String text) =>
        find.descendant(of: header, matching: find.text(text));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    void expectHeading(String text) {
      final found = title(text);
      expect(found, findsOneWidget);
      expect(
        tester.renderObject<RenderParagraph>(found).didExceedMaxLines,
        isFalse,
      );
      expect(
        tester.getTopLeft(found).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(find.byTooltip('Undo')).dy),
      );
      expect(tester.takeException(), isNull);
    }

    Future<void> navigate(String view) async {
      await tap(find.byTooltip('Navigation'));
      final choice = find.byKey(ValueKey('perspective-$view'));
      if (choice.hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          choice.hitTestable(),
          70,
          scrollable: find.descendant(
            of: find.byType(PerspectiveRail),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();
      }
      await tap(choice);
    }

    expectHeading('Inbox');
    final narrowSize = tester.widget<Text>(title('Inbox')).style!.fontSize!;
    await tester.binding.setSurfaceSize(const Size(430, 860));
    await tester.pumpAndSettle();
    final wider = tester.widget<Text>(title('Inbox'));
    expect(wider.style!.fontSize, greaterThan(narrowSize));
    expect(
      MediaQuery.textScalerOf(tester.element(title('Inbox'))).scale(20),
      26,
    );

    await tester.binding.setSurfaceSize(const Size(320, 568));
    await tester.pumpAndSettle();
    for (final view in ['Available', 'Forecast', 'History']) {
      await navigate(view);
      expectHeading(view);
    }
    await navigate('Review');
    await tap(find.widgetWithText(ListTile, projectName));
    expectHeading('Review');
    await navigate('Projects');
    await tap(find.widgetWithText(ListTile, projectName));
    expectHeading(projectName);
    await tap(find.byTooltip('Project settings'));
    expectHeading('Project details');
    await tap(find.byTooltip('Back to tasks'));
    await tap(find.byTooltip('Actions for Pack the tent'));
    await tap(find.text('Task details'));
    expectHeading('Task details');
  });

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
