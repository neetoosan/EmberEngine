import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/save_data.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/editor/hub/project_manifest.dart';
import 'package:ember_engine/editor/hub/project_package.dart';
import 'package:ember_engine/main_player.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';

/// An exported game: the package round-trips, and the standalone player runs its Ember Scripts.
void main() {
  testWidgets('exported game runs its .ember scripts in the player app', (tester) async {
    registerAllSubsystems();
    EmberScripts.instance.loadAll({}); // nothing left over from the editor
    final project = EmberProject(id: 'g', name: 'Scripted Game', renderPipeline: RenderPipelineMode.twoD, defaultSceneName: 'Main');
    project.scripts['mover.ember'] = 'var speed = 100;\nvoid onUpdate(dt) { self.x += Input.axis("horizontal") * speed * dt; }';
    project.scenes['Main'] = EmberScene(name: 'Main')
      ..addEntity(EmberEntity(name: 'Box')
        ..addComponent(Transform2DComponent(position: Vector2.zero()))
        ..addComponent(ScriptComponent(scriptName: 'mover.ember', vars: {'speed': 300})));

    // What Export writes, read back the way the player reads it
    final exported = ProjectPackageManager.importFromPackageString(ProjectPackageManager.exportToPackageString(project));
    expect(exported.scripts['mover.ember'], project.scripts['mover.ember']);

    await tester.pumpWidget(EmberPlayerApp(project: exported));
    await tester.pump(const Duration(milliseconds: 50));
    final box = EmberEngine.instance.activeScene.findByName('Box')!;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyD);
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyD);
    final x = box.getComponent<Transform2DComponent>()!.position.x;
    expect(x, greaterThan(100), reason: 'moved at the Inspector speed (300 px/s), not 0');
    expect(EmberScripts.instance.problems, isEmpty);

    EmberEngine.instance.stop();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the player writes "Saved on this device" values at once when the app goes to the background', (tester) async {
    registerAllSubsystems();
    // Memory only: no disk in this test.
    SaveData.supportDirectory = () async => throw const FileSystemException('no disk in tests');
    addTearDown(() => SaveData.supportDirectory = SaveData.defaultSupportDirectory);
    await tester.runAsync(() => SaveData.instance.open('player pause test'));
    var now = 0.0;
    GameValues.clock = () => now; // stands still: only a flush writes after the first change
    addTearDown(() => GameValues.clock = GameValues.defaultClock);
    final project = EmberProject(id: 'p', name: 'Pause Game', renderPipeline: RenderPipelineMode.twoD, defaultSceneName: 'Main');
    project.scripts[GameValues.fileName] =
        '[{"name":"best","type":"number","initial":0,"lifetime":"saved"}]';
    project.scripts['count.ember'] = 'void onUpdate(dt) { Game.data["best"] += 1; }';
    project.scenes['Main'] = EmberScene(name: 'Main')
      ..addEntity(EmberEntity(name: 'Counter')
        ..addComponent(Transform2DComponent(position: Vector2.zero()))
        ..addComponent(ScriptComponent(scriptName: 'count.ember')));

    await tester.pumpWidget(EmberPlayerApp(project: project));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final best = EmberScripts.instance.gameData['best'] as int;
    expect(best, greaterThan(2));
    expect(SaveData.instance.getInt('best'), lessThan(best), reason: 'waiting for the next once-a-second write');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(SaveData.instance.getInt('best'), EmberScripts.instance.gameData['best']);
    expect(EmberScripts.instance.problems, isEmpty);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    // Closing the window: saved values are written and flushed before it closes.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(SaveData.instance.getInt('best'), lessThan(EmberScripts.instance.gameData['best'] as int));
    // The exit waits for the write (a real future): run it outside the fake clock.
    final response = await tester.runAsync(() => tester.binding.handleRequestAppExit());
    expect(response, AppExitResponse.exit);
    expect(SaveData.instance.getInt('best'), EmberScripts.instance.gameData['best']);

    EmberEngine.instance.stop();
    await tester.pumpWidget(const SizedBox());
  });
}
