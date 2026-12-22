import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/core/transform3d.dart';
import 'package:ember_engine/editor/doctor.dart';
import 'package:ember_engine/editor/hub/project_manifest.dart';
import 'package:ember_engine/editor/project_session.dart';
import 'package:ember_engine/logic/block_catalog.dart';
import 'package:ember_engine/logic/block_labels.dart';
import 'package:ember_engine/logic/logic_files.dart';
import 'package:ember_engine/logic/object_values.dart';
import 'package:ember_engine/logic/rows_generator.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';

final cat = BlockCatalog.instance;

BlockUse use(String id, String blockId, [Map<String, Object?> args = const {}]) => BlockUse(id: id, blockId: blockId, args: args);

String sentence(String blockId, [Map<String, Object?> args = const {}]) => blockSentence(cat.byId(blockId)!, use('b', blockId, args));

RowsDoc oneRow(BlockUse event, {List<BlockUse> when = const [], List<BlockUse> then = const [], List<String> values = const []}) {
  final d = RowsDoc()..values.addAll([for (final v in values) LogicValue(name: v, type: GameValueType.number, initial: 0)]);
  d.rows.add(EventRow(id: 'r1', event: event, conditions: [...when], actions: [...then]));
  return d;
}

List<String> problems(RowsDoc d) => [for (final p in generateRows(d, logicName: 'T', gameValues: const []).problems) p.message];

void main() {
  setUp(() {
    EmberScripts.instance;
    GameValues.instance.set([]);
  });

  group('2. Doctor block names are whole sentences', () {
    late EmberProject p;
    late EmberScene scene;

    void logic(List<BlockUse> actions, {bool add3D = false}) {
      scene = EmberScene(name: 'Main');
      p = EmberProject(id: 'p', name: 'Logic', defaultSceneName: 'Main')..scenes['Main'] = scene;
      final file = LogicFiles.create(p, 'Coin');
      LogicFiles.save(p, file, oneRow(use('e1', 'event.frame'), then: actions));
      final coin = EmberEntity(name: 'Coin')..addComponent(Transform2DComponent(position: Vector2.zero()));
      LogicFiles.attach(coin, file);
      scene.addEntity(coin);
      if (add3D) {
        final cube = EmberEntity(name: 'Cube')..addComponent(Transform3DComponent());
        LogicFiles.attach(cube, file);
        scene.addEntity(cube);
      }
    }

    Future<String> details(String title) async {
      final report = await ProjectDoctor.run(DoctorInput.fromContent(ProjectSession.contentOf(p)), checkExports: false, assetExists: (_) async => true);
      return report.firstWhere((i) => i.title == title).details;
    }

    test('2D only: "Keep moving left at 100 pixels a second"', () async {
      logic([use('a1', 'act.dirMove', {'direction': 'left', 'speed': 100})], add3D: true);
      final d = await details('Logic components');
      expect(d, contains('"Keep moving left at 100 pixels a second" works on 2D objects only, and Cube (Main) is not 2D'));
      expect(d, isNot(contains('()')));
    });

    test('needs a component: the sentence with its values', () async {
      logic([use('a1', 'act.anim', {'clip': 'idle'}), use('a2', 'act.platformControls', {'jump': 'Space'})]);
      final d = await details('Logic components');
      expect(d, contains('"Play animation idle" needs Sprite Animator on Coin (Main)'));
      expect(d, contains('"Run and jump with the keyboard (jump: Space)" needs Platformer Controller 2D on Coin (Main)'));
      expect(d, isNot(contains('()')));
      expect(d, isNot(contains('jump: )')));
    });
  });

  group('3. what counts as changing a value', () {
    test('a declaration is not a write', () {
      expect(codeWrites('var speed = 1;', 'speed'), isFalse);
      expect(codeWrites('var  speed=1; print(speed);', 'speed'), isFalse);
      expect(memoryValues(oneRow(use('e', 'event.frame'), then: [use('c', 'act.code', {'code': 'var speed = 1;\nprint(speed);'})], values: ['speed'])), isEmpty);
    });

    test('??= is a write', () {
      expect(codeWrites('speed ??= 2;', 'speed'), isTrue);
      expect(memoryValues(oneRow(use('e', 'event.frame'), then: [use('c', 'act.code', {'code': 'speed ??= 2;'})], values: ['speed'])), {'speed'});
    });
  });

  group('5. health wording', () {
    test('this object / the thing it touched', () {
      expect(sentence('act.damage', {'who': 'self', 'amount': 1}), 'Hurt this object by 1');
      expect(sentence('act.damage', {'who': 'other', 'amount': 1}), 'Hurt the thing it touched by 1');
      expect(sentence('act.heal', {'who': 'self', 'amount': 2}), 'Heal this object by 2');
      expect(sentence('val.health', {'who': 'self'}), 'Health of this object');
      expect(sentence('val.maxHealth', {'who': 'other'}), 'Most health of the thing it touched');
      expect(cat.byId('act.defeat')!.label, 'Take all the health of {who}');
      expect(sentence('act.defeat', {'who': 'other'}), 'Take all the health of the thing it touched');
      expect(sentence('act.defeat', {'who': 'self'}), 'Take all the health of this object');
      expect(sentence('act.destroy', {'who': 'self'}), 'Remove this', reason: 'other blocks keep "this"');
    });
  });

  group('6. the first sentence of an auto block', () {
    test('cut before a code word starting the next sentence; no full stop after … or :', () {
      expect(cat.byId('auto.destroy')!.doc, 'Removes an entity at the end of the frame.');
      expect(cat.byId('auto.solidAt')!.doc, 'true if a solid tile covers this point (walls, water, trees).');
      expect(cat.byId('auto.pi')!.doc, '3.14159…');
      expect(BlockCatalog.firstSentence('Returns this:'), 'Returns this:');
      expect(BlockCatalog.firstSentence('One. Two.'), 'One.');
      expect(BlockCatalog.firstSentence('No stop'), 'No stop.');
    });
  });

  group('8. messages', () {
    test('a damaged compare lists the choices by their labels without the slot label', () {
      final m = problems(oneRow(use('e', 'event.frame'), when: [use('c', 'cond.compare', {'a': 1, 'op': '=>', 'b': 2})])).single;
      expect(m, 'Pick how to compare: is, is not, is less than, is at most, is more than, is at least.');
      expect(m, isNot(contains('…')));
    });

    test('every choice slot says what to pick', () {
      for (final b in cat.friendly) {
        for (final sl in b.slots.where((sl) => sl.type == SlotType.choice)) {
          expect(sl.pick, isNotNull, reason: '${b.id}.${sl.name}');
        }
      }
    });

    test('a known block of the wrong kind in a slot: "This block can\'t go here."', () {
      final misplaced = {'block': use('v', 'act.restart').toJson()};
      expect(problems(oneRow(use('e', 'event.frame'), then: [use('a', 'act.setPos', {'x': misplaced, 'y': 0})])).single,
          "This block can't go here.");
      expect(problems(oneRow(use('e', 'act.restart'))).single, "This block can't go here.");
      expect(problems(oneRow(use('e', 'event.frame'), when: [use('c', 'act.restart')])).single, "This block can't go here.");
      expect(problems(oneRow(use('e', 'event.frame'), then: [use('a', 'cond.chance')])).single, "This block can't go here.");
      expect(problems(oneRow(use('e', 'event.frame'), then: [use('a', 'act.nope')])).single, contains('newer Ember'));
    });
  });
}
