import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ember_engine/core/save_data.dart';
import 'package:ember_engine/editor/hub/project_manifest.dart';
import 'package:ember_engine/editor/logic/game_values_dialog.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';

const best = GameValue(name: 'best', type: GameValueType.number, initial: 0, lifetime: GameValueLifetime.saved);
const score = GameValue(name: 'score', type: GameValueType.number, initial: 0);

Future<void> openGameValues(WidgetTester tester, EmberProject p) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
    builder: (ctx) => TextButton(onPressed: () => GameValuesDialog.show(ctx, p), child: const Text('open')),
  ))));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  late EmberProject p;
  setUpAll(() => EmberScripts.instance);
  setUp(() async {
    SaveData.supportDirectory = () async => throw const FileSystemException('no disk in tests');
    await SaveData.instance.open('dialog test'); // memory only
    p = EmberProject(id: 'p', name: 'P');
  });
  tearDownAll(() => SaveData.supportDirectory = SaveData.defaultSupportDirectory);

  testWidgets('the lifetime dropdown offers three lifetimes, with tooltips, and saves "Saved on this device"', (tester) async {
    GameValues.instance.set([score]);
    await openGameValues(tester, p);
    await tester.tap(find.text('Back to start on restart'));
    await tester.pumpAndSettle();
    expect(find.text('Kept until the game closes'), findsWidgets);
    expect(find.byTooltip('Kept after the game is closed, on this computer, phone or browser. Best score, unlocked levels.'), findsWidgets);
    expect(find.byTooltip('Lives, keys.'), findsWidgets);
    expect(find.byTooltip('Score.'), findsWidgets);
    await tester.tap(find.text('Saved on this device').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(GameValues.instance.byName('score')!.lifetime, GameValueLifetime.saved);
    expect(p.scripts[GameValues.fileName], contains('"saved"'));
  });

  testWidgets('7. "Forget saved values (editor)" removes only the saved game-value keys', (tester) async {
    GameValues.instance.set([best, score]);
    SaveData.instance.setInt('best', 9);
    SaveData.instance.setInt('score', 4);
    SaveData.instance.setInt('arena_best', 2);
    await openGameValues(tester, p);
    await tester.tap(find.text('Forget saved values (editor)'));
    await tester.pumpAndSettle();
    expect(SaveData.instance.has('best'), isFalse);
    expect(SaveData.instance.getInt('score'), 4);
    expect(SaveData.instance.getInt('arena_best'), 2);
    expect(find.textContaining('Forgot 1 saved value'), findsOneWidget);
  });

  testWidgets('9. renaming a saved value warns that players\' saves start over', (tester) async {
    GameValues.instance.set([best, score]);
    await openGameValues(tester, p);
    const warning = "Players' saved best will start over.";
    expect(find.text(warning), findsNothing);
    await tester.enterText(find.byKey(const Key('game-value-name')).first, 'topScore');
    await tester.pump();
    expect(find.text(warning), findsOneWidget);
    await tester.enterText(find.byKey(const Key('game-value-name')).last, 'points');
    await tester.pump();
    expect(find.textContaining("Players' saved score"), findsNothing, reason: 'score is not saved');
    await tester.enterText(find.byKey(const Key('game-value-name')).first, 'best');
    await tester.pump();
    expect(find.text(warning), findsNothing, reason: 'back to its name');
  });
}
