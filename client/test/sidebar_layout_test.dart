import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart' show MethodChannel, MethodCall;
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

    Finder handle(String label) =>
        find.byWidgetPredicate((w) => w is SidebarDivider && w.label == label);
    final rail = find.byType(PerspectiveRail);
    final originalRail = tester.getSize(rail).width;
    await tester.drag(handle('Resize navigation'), const Offset(40, 0));
    await tester.pumpAndSettle();
    expect(tester.getSize(rail).width, greaterThan(originalRail));
    final edge = handle('Resize details');
    final before = tester.getCenter(edge).dx;
    await tester.drag(edge, const Offset(-100, 0));
    await tester.pumpAndSettle();
    final after = tester.getCenter(edge).dx;
    expect(after, lessThan(before));
    expect(
      tester.getSize(find.byKey(const ValueKey('task-pane'))).width,
      greaterThanOrEqualTo(400),
    );
    await resize(768, 1024);
    await resize(1180, 820);
    expect(tester.getCenter(edge).dx, after);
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
    final divider = find.byWidgetPredicate(
      (w) => w is SidebarDivider && w.label == 'Resize sidebar',
    );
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

  testWidgets(
    'Project drag moves a subtree and keeps details open',
    (tester) async {
      final mac = defaultTargetPlatform == TargetPlatform.macOS;
      const channel = MethodChannel('theflow/window_toolbar');
      final messenger = tester.binding.defaultBinaryMessenger;
      if (mac) {
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => call.method == 'configure' ? true : null,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      }
      final dir = await Directory.systemTemp.createTemp(
        'theflow-project-drop-',
      );
      addTearDown(() => dir.delete(recursive: true));
      final store = InboxStore('${dir.path}/tasks.sqlite');
      final source = await store.createProject('Garden');
      final destination = await store.createProject('House');
      await store.capture('Plan beds', source.id);
      final task = (await store.list(source.id)).single;
      await store.capture('Measure', source.id, task.key);
      await store.capture('Paint fence', destination.id);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1180, 820);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.binding.setSurfaceSize(const Size(1180, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(TheFlowApp(openDatabase: () async => store));
      await tester.pumpAndSettle();

      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('perspective-Projects')));
      await tap(find.byKey(ValueKey('project-drop-${source.id}')));
      if (mac) {
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(const MethodCall('toggleDetails')),
          null,
        );
        await tester.pumpAndSettle();
      } else {
        await tap(find.byTooltip('Project settings'));
      }
      final title = find.descendant(
        of: find.byType(ReorderableListView),
        matching: find.text('Plan beds'),
      );
      await tap(title);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('Task details'), findsOneWidget);
      await tap(find.byKey(ValueKey('project-drop-${source.id}')));
      expect(find.text('Project details'), findsOneWidget);
      await tap(title);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      final drag = await tester.startGesture(
        tester.getCenter(title),
        kind: mac ? PointerDeviceKind.mouse : PointerDeviceKind.touch,
      );
      await drag.moveBy(const Offset(-40, 0));
      await tester.pump();
      for (final project in [source, destination]) {
        final target = find.byKey(ValueKey('project-drop-${project.id}'));
        await drag.moveTo(tester.getCenter(target));
        await tester.pump();
        final row = find.descendant(
          of: target,
          matching: find.byType(ListTile),
        );
        expect(
          tester.widget<ListTile>(row).tileColor != null,
          project == destination,
        );
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(await store.list(source.id), isEmpty);
      final moved = await store.list(destination.id);
      expect(moved.singleWhere((t) => t.id == task.id).position, 1);
      expect(moved.singleWhere((t) => t.name == 'Measure').parent, task.key);
      expect(find.text('Project details'), findsOneWidget);
      await tap(find.byKey(ValueKey('project-drop-${destination.id}')));
      expect(find.text('Project details'), findsOneWidget);
      expect(title, findsOneWidget);
      await tap(find.byTooltip('Undo'));
      expect((await store.list(source.id)).length, 2);
      expect((await store.list(destination.id)).single.name, 'Paint fence');
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    }),
  );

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
