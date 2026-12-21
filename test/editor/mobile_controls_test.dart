import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ember_engine/core/input.dart';
import 'package:ember_engine/core/player_input.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/core/touch_layout.dart';
import 'package:ember_engine/editor/hub/game_exporter.dart';
import 'package:ember_engine/editor/hub/project_manifest.dart';
import 'package:ember_engine/editor/hub/template_manifest.dart';
import 'package:ember_engine/editor/mobile/virtual_joystick.dart';
import 'package:ember_engine/editor/panels/project_settings_dialog.dart';
import 'package:ember_engine/editor/panels/touch_controls_editor.dart';
import 'package:ember_engine/subsystems/two_d/camera2d.dart';

Future<void> phone(WidgetTester tester, TouchLayout layout) async {
  tester.view.physicalSize = const Size(900, 420);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: Stack(children: [Positioned.fill(child: TouchControlsOverlay(layout: layout))]))));
}

void main() {
  setUp(Input.reset);
  tearDown(Input.reset);

  test('orientation and touch controls are saved with the project', () {
    final g = GameSettings(
      orientation: 'portrait',
      touch: TouchLayout(stick: true, stickKeys: true, buttons: [TouchButton(label: 'Jump', key: 'Space', icon: 'jump')]),
    );
    final back = GameSettings.fromJson(jsonDecode(jsonEncode(g.toJson())));
    expect(back.orientation, 'portrait');
    expect(back.touchLayout.stick, isTrue);
    expect(back.touchLayout.stickKeys, isTrue);
    expect(back.touchLayout.buttons.single.key, 'Space');
    expect(back.touchLayout.summary, 'Joystick + Jump');

    // Projects saved before these settings: the classic controls, orientation from the camera
    final old = GameSettings.fromJson({'buildNumber': 3});
    expect(old.touch, isNull);
    expect(old.touchLayout.summary, 'Joystick + Jump, Fire, Sprint');
    final project = EmberProject(id: 'x', name: 'Tall')..game = old;
    project.scenes['Main'] = EmberScene(name: 'Main')
      ..addEntity(EmberEntity(name: 'Camera')
        ..addComponent(Transform2DComponent())
        ..addComponent(Camera2DComponent(designWidth: 540, designHeight: 960)));
    project.defaultSceneName = 'Main';
    expect(project.orientation, GameOrientation.portrait);
    project.game.orientation = 'auto';
    expect(project.orientation, GameOrientation.auto);
  });

  test('every template comes with controls that fit how it is played', () {
    for (final t in TemplateCatalog.templates) {
      final p = t.createProject(name: t.title);
      expect(p.game.orientation, t.type == ProjectTemplateType.tapBlocks ? 'portrait' : 'landscape', reason: t.title);
      expect(p.game.touch, isNotNull, reason: t.title);
      expect(TouchControlsEditor.isValid(p.game.touchLayout), isTrue, reason: '${t.title}: every button presses a real key');
    }
    TouchLayout of(ProjectTemplateType type) => TemplateCatalog.getByType(type).createProject(name: 'x').game.touchLayout;
    expect(of(ProjectTemplateType.nova).stick, isFalse, reason: 'Nova is flown by dragging');
    expect(of(ProjectTemplateType.nova).buttons.single.label, 'Bomb');
    for (final tapGame in [ProjectTemplateType.pulse, ProjectTemplateType.gems, ProjectTemplateType.solitaire, ProjectTemplateType.bastion, ProjectTemplateType.flappy, ProjectTemplateType.tapBlocks]) {
      expect(of(tapGame).isEmpty, isTrue, reason: tapGame.name);
    }
    expect(of(ProjectTemplateType.clash).stickKeys, isTrue, reason: 'Clash reads W A S D');
    expect(of(ProjectTemplateType.kindred).summary, 'Joystick + Shoot, Dash');
    expect(TemplateCatalog.getByType(ProjectTemplateType.quest).createProject(name: 'x', orientation: GameOrientation.portrait).game.orientation, 'portrait');
  });

  test('exports lock the orientation: Android manifest value and the web app manifest', () {
    final p = TemplateCatalog.getByType(ProjectTemplateType.nova).createProject(name: 'Nova');
    expect(GameExporter.androidEnvironment(p)['EMBER_ORIENTATION'], 'sensorLandscape');
    p.game.orientation = 'portrait';
    expect(GameExporter.androidEnvironment(p)['EMBER_ORIENTATION'], 'sensorPortrait');
    p.game.orientation = 'auto';
    expect(GameExporter.androidEnvironment(p)['EMBER_ORIENTATION'], 'unspecified');
  });

  testWidgets('a game played by touching the screen shows no controls', (tester) async {
    await phone(tester, TouchLayout.none());
    expect(find.byType(Icon), findsNothing);
    expect(find.descendant(of: find.byType(TouchControlsOverlay), matching: find.byType(Listener)), findsNothing);
  });

  testWidgets('a button holds its key; an action button holds the action', (tester) async {
    await phone(tester, TouchLayout(buttons: [TouchButton(label: 'Jab', key: 'F', icon: 'attack'), TouchButton(label: 'Jump', key: 'action:jump', icon: 'jump')]));
    expect(find.text('JAB'), findsOneWidget);
    expect(find.text('JUMP'), findsOneWidget);
    final jab = await tester.startGesture(tester.getCenter(find.text('JAB')));
    await tester.pump();
    expect(Input.isKeyPressed(LogicalKeyboardKey.keyF), isTrue);
    final jump = await tester.startGesture(tester.getCenter(find.text('JUMP')));
    await tester.pump();
    expect(Input.isActionPressed('jump'), isTrue, reason: 'two fingers, two buttons');
    await jab.up();
    await jump.up();
    await tester.pump();
    expect(Input.isKeyPressed(LogicalKeyboardKey.keyF), isFalse);
    expect(Input.isActionPressed('jump'), isFalse);
  });

  testWidgets('the joystick moves Input.move and player 1, and can hold W A S D', (tester) async {
    await phone(tester, TouchLayout(stick: true, stickKeys: true));
    final centre = tester.getCenter(find.descendant(of: find.byType(TouchControlsOverlay), matching: find.byType(Listener)).first);
    final g = await tester.startGesture(centre);
    await g.moveBy(const Offset(60, 0));
    await tester.pump();
    expect(Input.getMovementVector().x, greaterThan(0.9));
    expect(PlayerControls.of(0).move.x, greaterThan(0.9));
    expect(Input.isKeyPressed(LogicalKeyboardKey.keyD), isTrue);
    expect(Input.isKeyPressed(LogicalKeyboardKey.keyW), isFalse);
    await g.moveBy(const Offset(-60, -60));
    await tester.pump();
    expect(Input.isKeyPressed(LogicalKeyboardKey.keyD), isFalse);
    expect(Input.isKeyPressed(LogicalKeyboardKey.keyW), isTrue);
    await g.up();
    await tester.pump();
    expect(Input.getMovementVector().length, 0);
    expect(Input.isKeyPressed(LogicalKeyboardKey.keyW), isFalse);
  });

  testWidgets('Project Settings: pick portrait and edit the on-screen buttons', (tester) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final project = TemplateCatalog.getByType(ProjectTemplateType.nova).createProject(name: 'Nova');
    var saved = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Builder(builder: (ctx) => TextButton(onPressed: () async => saved = await ProjectSettingsDialog.show(ctx, project), child: const Text('open')))),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();

    await tester.tap(find.text('Portrait'));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('touch-add')));
    await tester.tap(find.byKey(const ValueKey('touch-add')));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('touch-key-1')), 'NotAKey');
    await tester.pump();
    expect(tester.widget<ElevatedButton>(find.byKey(const ValueKey('settings-save'))).onPressed, isNull, reason: 'unknown key');
    await tester.enterText(find.byKey(const ValueKey('touch-key-1')), 'Shift');
    await tester.enterText(find.byKey(const ValueKey('touch-label-1')), 'Focus');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('settings-save')));
    await tester.pumpAndSettle();
    expect(saved, isTrue);
    expect(project.game.orientation, 'portrait');
    expect(project.game.touchLayout.buttons.map((b) => '${b.label}:${b.key}'), ['Bomb:B', 'Focus:Shift']);
  });
}
