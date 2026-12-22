import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/editor/ember_editor_app.dart';
import 'package:ember_engine/editor/hub/project_launcher.dart';
import 'package:ember_engine/editor/panels/hierarchy_panel.dart';
import 'package:ember_engine/editor/panels/inspector_panel.dart';
import 'package:ember_engine/editor/panels/top_bar.dart';
import 'package:ember_engine/editor/ui_primitives/compact_controls.dart';

void main() {
  setUp(() {
    final engine = EmberEngine.instance;
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.threeD);
    engine.loadScene(EmberScene.createDefault3DScene());
    engine.clearLogs();
  });

  tearDown(() {
    EmberEngine.instance.stop();
  });

  testWidgets('Inspector entity name field updates immediately on selection change', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const EmberEditorApp(startInLauncher: false));
    await tester.pumpAndSettle();

    final engine = EmberEngine.instance;
    final entities = engine.activeScene.rootEntities;
    expect(entities.length, greaterThanOrEqualTo(2));
    final first = entities[0];
    final second = entities[1];

    // Select first entity
    engine.selectEntity(first);
    await tester.pumpAndSettle();
    final firstField = tester.widget<TextFormField>(find.byKey(ValueKey('entity-name-${first.id}')));
    expect(firstField.initialValue, first.name);

    // Switch to second entity
    engine.selectEntity(second);
    await tester.pumpAndSettle();
    final secondField = tester.widget<TextFormField>(find.byKey(ValueKey('entity-name-${second.id}')));
    expect(secondField.initialValue, second.name);
    expect(find.byKey(ValueKey('entity-name-${first.id}')), findsNothing);
  });

  testWidgets('Hierarchy search clear button clears controller text and restores entities', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const EmberEditorApp(startInLauncher: false));
    await tester.pumpAndSettle();

    final searchField = find.descendant(
      of: find.byType(HierarchyPanel),
      matching: find.byType(TextField),
    );
    expect(searchField, findsOneWidget);

    await tester.enterText(searchField, 'zzznomatch');
    await tester.pumpAndSettle();
    expect(find.text('Hero Cube'), findsNothing);
    expect(find.text('Clear filter'), findsOneWidget);

    // Tap the clear button tooltip inside the search bar
    await tester.tap(find.byTooltip('Clear filter'));
    await tester.pumpAndSettle();

    final fieldWidget = tester.widget<TextField>(searchField);
    expect(fieldWidget.controller?.text ?? '', isEmpty);
    expect(find.text('Hero Cube'), findsOneWidget);
  });

  testWidgets('Panel resize handles exist and Top Bar toggles work without overflow at 1920 and 1280', (tester) async {
    addTearDown(tester.view.reset);

    for (final size in const [Size(1920, 1080), Size(1280, 800)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(const EmberEditorApp(startInLauncher: false));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'No overflow at $size');

      expect(find.byType(EditorTopBar), findsOneWidget);
      expect(find.byType(HierarchyPanel), findsOneWidget);
      expect(find.byType(InspectorPanel), findsOneWidget);
      expect(find.byType(EmberResizeHandle), findsNWidgets(2));

      // Toggle Hierarchy off and back on via Top Bar
      await tester.tap(find.byTooltip('Hide Hierarchy (Ctrl+B)'));
      await tester.pumpAndSettle();
      expect(find.byType(HierarchyPanel), findsNothing);
      await tester.tap(find.byTooltip('Show Hierarchy (Ctrl+B)'));
      await tester.pumpAndSettle();
      expect(find.byType(HierarchyPanel), findsOneWidget);

      // Toggle Inspector off and back on via Top Bar
      await tester.tap(find.byTooltip('Hide Inspector (Ctrl+I)'));
      await tester.pumpAndSettle();
      expect(find.byType(InspectorPanel), findsNothing);
      await tester.tap(find.byTooltip('Show Inspector (Ctrl+I)'));
      await tester.pumpAndSettle();
      expect(find.byType(InspectorPanel), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'No overflow after toggling at $size');
    }
  });

  testWidgets('Play mode indicator renders on play and hides on stop', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const EmberEditorApp(startInLauncher: false));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('PLAYING'), findsNothing);
    expect(find.text('PAUSED'), findsNothing);

    final engine = EmberEngine.instance;
    engine.play();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('PLAYING'), findsOneWidget);

    engine.pause();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('PAUSED'), findsOneWidget);

    engine.stop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('PLAYING'), findsNothing);
    expect(find.text('PAUSED'), findsNothing);
  });

  testWidgets('Project Launcher pipeline filter pills filter templates and All restores list', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: ProjectLauncherScreen(onOpenProject: (_) {}),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2D Platformer Adventure'), findsOneWidget);

    // Filter to Visual Logic
    await tester.tap(find.text('Visual Logic'));
    await tester.pumpAndSettle();
    expect(find.text('Platformer Blocks'), findsOneWidget);
    expect(find.text('2D Platformer Adventure'), findsNothing);

    // Filter to 3D
    await tester.tap(find.text('3D'));
    await tester.pumpAndSettle();
    expect(find.text('Platformer Blocks'), findsNothing);
    expect(find.text('Ember Arena'), findsOneWidget);

    // Back to All
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(find.text('2D Platformer Adventure'), findsOneWidget);
  });

  testWidgets('Bottom Drawer shows live error/warning counts and quick-jump tabs', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final engine = EmberEngine.instance;
    engine.log('Test warning', severity: LogSeverity.warning, source: 'Test');
    engine.log('Test error 1', severity: LogSeverity.error, source: 'Test');
    engine.log('Test error 2', severity: LogSeverity.error, source: 'Test');

    await tester.pumpWidget(const EmberEditorApp(startInLauncher: false));
    await tester.pumpAndSettle();

    // Collapsed bar shows error (2) and warning (1) pill badges + quick-jump labels
    expect(find.text('Console & Assets'), findsOneWidget);
    expect(find.text('2'), findsWidgets);
    expect(find.text('1'), findsWidgets);

    // Quick-jump straight to Logic tab
    await tester.tap(find.text('Logic').first);
    await tester.pumpAndSettle();
    expect(find.text('Asset Browser'), findsOneWidget);
    expect(find.text('Tilemap Palette'), findsOneWidget);
  });
}
