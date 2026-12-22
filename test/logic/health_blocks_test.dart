import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/editor/doctor.dart';
import 'package:ember_engine/editor/hub/project_manifest.dart';
import 'package:ember_engine/editor/project_session.dart';
import 'package:ember_engine/logic/block_catalog.dart';
import 'package:ember_engine/logic/rows_generator.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/api.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/combat/combat.dart';
import 'package:ember_engine/subsystems/two_d/flame_components.dart';

EmberEngine get engine => EmberEngine.instance;
EmberScripts get scripts => EmberScripts.instance;

BlockUse b(String id, String block, [Map<String, Object?>? args]) => BlockUse(id: id, blockId: block, args: args);
LogicValue number(String name, num initial) => LogicValue(name: name, type: GameValueType.number, initial: initial);

/// A logic's generated script, checked for problems.
String generate(RowsDoc doc, String name) {
  final g = generateRows(doc, logicName: name, gameValues: const []);
  expect(g.problems, isEmpty, reason: '${g.problems}');
  expect(EmberScripts.check('$name.rows.ember', g.source), isNull, reason: g.source);
  return g.source;
}

/// Hurts whatever tagged [tag] touches it, by 1 (or takes all its health).
RowsDoc spikeLogic({String tag = 'player', bool defeat = false}) => RowsDoc()
  ..rows.add(EventRow(id: 'r1', event: b('b1', 'event.touched', {'who': {'kind': 'tag', 'value': tag}}), actions: [
    defeat ? b('b2', 'act.defeat', {'who': 'other'}) : b('b2', 'act.damage', {'who': 'other', 'amount': 1}),
  ]));

/// Counts "When it gets hurt" and "When its health runs out".
RowsDoc heroLogic() => RowsDoc()
  ..values.addAll([number('hurts', 0), number('deaths', 0), number('hp', 0), number('most', 0)])
  ..rows.addAll([
    EventRow(id: 'r1', event: b('b1', 'event.damaged'), actions: [b('b2', 'act.add', {'amount': 1, 'target': {'logic': 'hurts'}})]),
    EventRow(id: 'r2', event: b('b3', 'event.dies'), actions: [b('b4', 'act.add', {'amount': 1, 'target': {'logic': 'deaths'}})]),
    EventRow(id: 'r3', event: b('b5', 'event.frame'), actions: [
      b('b6', 'act.set', {'target': {'logic': 'hp'}, 'value': {'block': b('b7', 'val.health', {'who': 'self'}).toJson()}}),
      b('b8', 'act.set', {'target': {'logic': 'most'}, 'value': {'block': b('b9', 'val.maxHealth', {'who': 'self'}).toJson()}}),
    ]),
  ]);

EmberEntity box(String name, Vector2 at, {Set<String> tags = const {}, String? script, HealthComponent? health}) {
  final e = EmberEntity(name: name, tags: {...tags})
    ..addComponent(Transform2DComponent(position: at, size: Vector2(20, 20)))
    ..addComponent(FlameHitbox2DComponent(size: Vector2(20, 20), isSolid: false));
  if (script != null) e.addComponent(ScriptComponent(scriptName: script));
  if (health != null) e.addComponent(health);
  return e;
}

Object? field(EmberEntity e, String name) => (e.getComponent<ScriptComponent>()!.scriptInstance as EmberScriptBehavior).field(name);

void steps(int n) {
  for (var i = 0; i < n; i++) {
    engine.step();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    registerAllSubsystems();
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
    GameValues.instance.set([]);
    scripts.loadAll({});
  });
  tearDown(() {
    expect(scripts.problems.map((p) => '$p'), isEmpty, reason: 'scripts ran without errors');
    engine.stop();
  });

  group('10. exact code', () {
    test('damage, heal, defeat, health and most health, for self and for other', () {
      final doc = RowsDoc()
        ..values.addAll([number('a', 0), number('c', 0)])
        ..rows.add(EventRow(id: 'r1', event: b('b1', 'event.touched', {'who': {'kind': 'any'}}), actions: [
          b('b2', 'act.damage'),
          b('b3', 'act.damage', {'who': 'self', 'amount': {'formula': 'a + 1'}}),
          b('b4', 'act.heal'),
          b('b5', 'act.heal', {'who': 'other', 'amount': 2}),
          b('b6', 'act.defeat'),
          b('b7', 'act.defeat', {'who': 'self'}),
          b('b8', 'act.set', {'target': {'logic': 'a'}, 'value': {'block': b('b9', 'val.health').toJson()}}),
          b('b10', 'act.set', {'target': {'logic': 'c'}, 'value': {'block': b('b11', 'val.maxHealth', {'who': 'other'}).toJson()}}),
          b('b12', 'act.set', {'target': {'logic': 'a'}, 'value': {'block': b('b13', 'val.health', {'who': 'other'}).toJson()}}),
          b('b14', 'act.set', {'target': {'logic': 'c'}, 'value': {'block': b('b15', 'val.maxHealth').toJson()}}),
        ]));
      expect(
          generate(doc, 'T'),
          contains('    if (other.has("Health")) other.health.damage(1);\n'
              '    if (self.has("Health")) self.health.damage((a + 1));\n'
              '    if (self.has("Health")) self.health.heal(1);\n'
              '    if (other.has("Health")) other.health.heal(2);\n'
              '    if (other.has("Health")) other.health.kill();\n'
              '    if (self.has("Health")) self.health.kill();\n'
              '    a = self.hp;\n'
              '    c = other.maxHp;\n'
              '    a = other.hp;\n'
              '    c = self.maxHp;\n'));
    });

    test('labels, the Health category, and the relabelled Health events', () {
      final cat = BlockCatalog.instance;
      expect(cat.byId('act.damage')!.label, 'Hurt {who} by {amount}');
      expect(cat.byId('act.heal')!.label, 'Heal {who} by {amount}');
      expect(cat.byId('act.defeat')!.label, 'Take all the health of {who}');
      expect(cat.byId('val.health')!.label, 'Health of {who}');
      expect(cat.byId('val.maxHealth')!.label, 'Most health of {who}');
      expect([for (final d in cat.friendly) if (d.category == 'Health') d.id], ['act.damage', 'act.heal', 'act.defeat', 'val.health', 'val.maxHealth']);
      expect(cat.byId('act.damage')!.slot('who')!.defaultValue, 'other');
      expect(cat.byId('act.heal')!.slot('who')!.defaultValue, 'self');
      expect(cat.byId('act.defeat')!.slot('who')!.defaultValue, 'other');
      expect(cat.byId('event.damaged')!.label, 'When it gets hurt');
      expect(cat.byId('event.dies')!.label, 'When its health runs out');
      for (final id in ['event.damaged', 'event.dies']) {
        expect(cat.byId(id)!.requires, ['HealthComponent']);
        expect(cat.byId(id)!.category, 'Events');
      }
    });

    test('"other" outside a touch row is a problem', () {
      final doc = RowsDoc()..rows.add(EventRow(id: 'r1', event: b('b1', 'event.frame'), actions: [b('b2', 'act.damage')]));
      final g = generateRows(doc, logicName: 'T', gameValues: const []);
      expect(g.problems.single.elementId, 'b2');
      expect(g.problems.single.message, contains('only works in rows that start with "When it touches"'));
    });
  });

  group('11. without Health', () {
    test('hurting an object without Health does nothing and is no error; hp and maxHp are 0', () {
      scripts.loadAll({
        'Spike.rows.ember': generate(spikeLogic(), 'Spike'),
        'Hero.rows.ember': generate(heroLogic(), 'Hero'),
      });
      final hero = box('Hero', Vector2(100, 100), tags: {'player'}, script: 'Hero.rows.ember');
      engine.loadScene(EmberScene(name: 'S')
        ..addEntity(hero)
        ..addEntity(box('Spike', Vector2(105, 100), script: 'Spike.rows.ember')));
      steps(3);
      expect(field(hero, 'hurts'), 0);
      expect(field(hero, 'hp'), 0);
      expect(field(hero, 'most'), 0);
    });
  });

  group('12. runtime', () {
    late EmberEntity hero;
    late HealthComponent health;

    void touch(bool on) {
      hero.getComponent<Transform2DComponent>()!.position = on ? Vector2(105, 100) : Vector2(400, 100);
      steps(1);
    }

    setUp(() {
      scripts.loadAll({
        'Spike.rows.ember': generate(spikeLogic(), 'Spike'),
        'Hero.rows.ember': generate(heroLogic(), 'Hero'),
      });
      health = HealthComponent(maxHealth: 3, team: 'player', destroyOnDeath: false, invulnerableTime: 1.0);
      hero = box('Hero', Vector2(400, 100), tags: {'player'}, script: 'Hero.rows.ember', health: health);
      engine.loadScene(EmberScene(name: 'S')
        ..addEntity(hero)
        ..addEntity(box('Spike', Vector2(100, 100), script: 'Spike.rows.ember')));
      steps(1);
    });

    test('spikes take a player-team hero from 3 to 2 and "When it gets hurt" fires; a second touch while invulnerable does nothing', () {
      expect(field(hero, 'hp'), 3);
      expect(field(hero, 'most'), 3);
      touch(true);
      steps(1);
      expect(health.health, 2);
      expect(field(hero, 'hurts'), 1);
      expect(field(hero, 'hp'), 2);
      touch(false);
      touch(true);
      expect(health.health, 2, reason: 'still invulnerable');
      expect(field(hero, 'hurts'), 1);
    });

    test('at 0 "When its health runs out" fires once and the hero is not removed', () {
      for (var i = 0; i < 3; i++) {
        touch(true);
        touch(false);
        steps(65); // past the second of invulnerability
      }
      expect(health.health, 0);
      expect(field(hero, 'hurts'), 3);
      expect(field(hero, 'deaths'), 1);
      expect(engine.activeScene.findByName('Hero'), isNotNull);
      expect(hero.scene, isNotNull);
    });
  });

  group('13. friendly fire', () {
    test('a monster hurting a monster does nothing', () {
      scripts.loadAll({'Spike.rows.ember': generate(spikeLogic(tag: 'enemy'), 'Spike')});
      final slime = box('Slime', Vector2(105, 100), tags: {'enemy'}, health: HealthComponent());
      engine.loadScene(EmberScene(name: 'S')
        ..addEntity(slime)
        ..addEntity(box('Spike', Vector2(100, 100), script: 'Spike.rows.ember', health: HealthComponent())));
      steps(3);
      expect(slime.getComponent<HealthComponent>()!.health, 3);
    });

    test('the Doctor warns: "They\'re on the same team, so nothing gets hurt."', () async {
      final p = EmberProject(id: 'ff', name: 'FF', renderPipeline: RenderPipelineMode.twoD, defaultSceneName: 'Main');
      p.scripts['Spike.rows'] = spikeLogic(tag: 'enemy').toJsonText();
      p.scripts['Spike.rows.ember'] = generate(spikeLogic(tag: 'enemy'), 'Spike');
      p.scenes['Main'] = EmberScene(name: 'Main')
        ..addEntity(box('Slime', Vector2(0, 0), tags: {'enemy'}, health: HealthComponent()))
        ..addEntity(box('Spike', Vector2(50, 0), script: 'Spike.rows.ember', health: HealthComponent()));
      final items = await ProjectDoctor.run(DoctorInput.fromContent(ProjectSession.contentOf(p)), checkExports: false, assetExists: (_) async => true);
      final item = items.firstWhere((i) => i.title == 'Logic health');
      expect(item.status, HealthStatus.warning);
      expect(item.details, contains("They're on the same team, so nothing gets hurt."));
      expect(item.details, contains('Spike'));

      // Another team: no warning.
      p.scenes['Main']!.findByName('Slime')!.getComponent<HealthComponent>()!.team = 'enemy';
      final again = await ProjectDoctor.run(DoctorInput.fromContent(ProjectSession.contentOf(p)), checkExports: false, assetExists: (_) async => true);
      expect(again.where((i) => i.title == 'Logic health' && i.status != HealthStatus.passed), isEmpty);
    });
  });

  group('14. Take all health', () {
    test('ignores invulnerability and fires the death event once', () {
      scripts.loadAll({
        'Lava.rows.ember': generate(spikeLogic(defeat: true), 'Lava'),
        'Hero.rows.ember': generate(heroLogic(), 'Hero'),
      });
      final health = HealthComponent(maxHealth: 3, team: 'player', destroyOnDeath: false, invulnerableTime: 5);
      final hero = box('Hero', Vector2(400, 100), tags: {'player'}, script: 'Hero.rows.ember', health: health);
      engine.loadScene(EmberScene(name: 'S')
        ..addEntity(hero)
        ..addEntity(box('Lava', Vector2(100, 100), script: 'Lava.rows.ember')));
      steps(1);
      health.damage(1); // now invulnerable for 5 s
      expect(health.isInvulnerable, isTrue);
      hero.getComponent<Transform2DComponent>()!.position = Vector2(105, 100);
      steps(2);
      expect(health.health, 0);
      expect(field(hero, 'deaths'), 1);
      hero.getComponent<Transform2DComponent>()!.position = Vector2(400, 100);
      steps(1);
      hero.getComponent<Transform2DComponent>()!.position = Vector2(105, 100);
      steps(2);
      expect(field(hero, 'deaths'), 1, reason: 'once');
    });

    test('kill() is bound on Health and documented', () {
      scripts.loadAll({'k.ember': 'var hp = 1;\nvoid onStart() { self.health.kill(); hp = self.hp; }'});
      final e = EmberEntity(name: 'K')
        ..addComponent(Transform2DComponent(position: Vector2.zero()))
        ..addComponent(HealthComponent(destroyOnDeath: false))
        ..addComponent(ScriptComponent(scriptName: 'k.ember'));
      engine.loadScene(EmberScene(name: 'S')..addEntity(e));
      steps(1);
      expect(e.getComponent<HealthComponent>()!.isDead, isTrue);
      expect(field(e, 'hp'), 0);
      final docs = ScriptApi.members('Entity').map((m) => '${m.name}: ${m.doc}').join('\n');
      expect(docs, contains('kill()'));
      expect(ScriptApi.members('Entity').map((m) => m.name), containsAll(['hp', 'maxHp']));
    });
  });

  group('15. the Health factory', () {
    test('on an object tagged player: team player, not removed on death; otherwise the defaults', () {
      final player = EmberEntity(name: 'P', tags: {'player'});
      final h = HealthComponent.forObject(player);
      expect(h.team, 'player');
      expect(h.destroyOnDeath, isFalse);
      final other = HealthComponent.forObject(EmberEntity(name: 'O'));
      expect(other.team, 'monster');
      expect(other.destroyOnDeath, isTrue);
    });
  });

  group('16. Doctor: hurting this object without Health', () {
    EmberProject project() {
      final hurt = RowsDoc()..rows.add(EventRow(id: 'r1', event: b('b1', 'event.frame'), actions: [b('b2', 'act.damage', {'who': 'self'})]));
      final p = EmberProject(id: 'h', name: 'H', renderPipeline: RenderPipelineMode.twoD, defaultSceneName: 'Main');
      p.scripts['Hurt.rows'] = hurt.toJsonText();
      p.scripts['Hurt.rows.ember'] = generate(hurt, 'Hurt');
      final ouch = RowsDoc()..rows.add(EventRow(id: 'r1', event: b('b1', 'event.damaged'), actions: [b('b2', 'act.sound', {'sound': 'hit', 'volume': 1})]));
      p.scripts['Ouch.rows'] = ouch.toJsonText();
      p.scripts['Ouch.rows.ember'] = generate(ouch, 'Ouch');
      p.scenes['Main'] = EmberScene(name: 'Main')
        ..addEntity(box('Box', Vector2.zero(), script: 'Hurt.rows.ember'))
        ..addEntity(box('Hero', Vector2.zero(), tags: {'player'}, script: 'Ouch.rows.ember'));
      return p;
    }

    test('a warning with a Fix that adds Health', () async {
      final p = project();
      List<({String scene, String name})>? asked;
      final items = await ProjectDoctor.run(
        DoctorInput.fromContent(ProjectSession.contentOf(p)),
        checkExports: false,
        assetExists: (_) async => true,
        onAddHealth: (objects) => asked = objects,
      );
      final item = items.firstWhere((i) => i.title == 'Logic health');
      expect(item.status, HealthStatus.warning);
      expect(item.details, contains('"Hurt this object" needs Health on Box (Main)'));
      expect(item.details, contains('"When it gets hurt" needs Health on Hero (Main)'));
      expect(items.firstWhere((i) => i.title == 'Logic components').status, HealthStatus.passed, reason: 'a warning, not a failure');
      expect(item.actionLabel, 'Add Health');
      item.action!();
      expect(asked, unorderedEquals([(scene: 'Main', name: 'Box'), (scene: 'Main', name: 'Hero')]));

      expect(ProjectDoctor.addHealth(asked!, (scene) => p.scenes[scene]), 2);
      final hero = p.scenes['Main']!.findByName('Hero')!.getComponent<HealthComponent>()!;
      expect(hero.team, 'player');
      expect(hero.destroyOnDeath, isFalse);
      expect(p.scenes['Main']!.findByName('Box')!.getComponent<HealthComponent>()!.team, 'monster');

      final after = await ProjectDoctor.run(DoctorInput.fromContent(ProjectSession.contentOf(p)), checkExports: false, assetExists: (_) async => true);
      expect(after.where((i) => i.title == 'Logic health' && i.status != HealthStatus.passed), isEmpty);
    });
  });

  group('review fixes', () {
    Future<List<DiagnosticReportItem>> doctor(EmberProject p, {void Function(List<({String scene, String name})>)? onAddHealth, void Function(Map<String, dynamic>)? edit}) {
      final content = ProjectSession.contentOf(p);
      edit?.call(content);
      return ProjectDoctor.run(DoctorInput.fromContent(content), checkExports: false, assetExists: (_) async => true, onAddHealth: onAddHealth);
    }

    EmberProject touchProject(RowsDoc logic, {HealthComponent? heroHealth}) {
      final p = EmberProject(id: 't', name: 'T', renderPipeline: RenderPipelineMode.twoD, defaultSceneName: 'Main');
      p.scripts['Spike.rows'] = logic.toJsonText();
      p.scripts['Spike.rows.ember'] = generate(logic, 'Spike');
      p.scenes['Main'] = EmberScene(name: 'Main')
        ..addEntity(box('Hero', Vector2.zero(), tags: {'player'}, health: heroHealth))
        ..addEntity(box('Spike', Vector2(50, 0), script: 'Spike.rows.ember'));
      return p;
    }

    test('1. spikes hurting a player that has no Health: a warning, and Add Health fixes it', () async {
      final p = touchProject(spikeLogic());
      List<({String scene, String name})>? asked;
      final item = (await doctor(p, onAddHealth: (o) => asked = o)).firstWhere((i) => i.title == 'Logic health');
      expect(item.status, HealthStatus.warning);
      expect(item.details, contains('"Hurt the thing it touched": nothing tagged "player" has Health (Hero (Main))'));
      expect(item.actionLabel, 'Add Health');
      item.action!();
      expect(asked, [(scene: 'Main', name: 'Hero')]);
      ProjectDoctor.addHealth(asked!, (s) => p.scenes[s]);
      expect(p.scenes['Main']!.findByName('Hero')!.getComponent<HealthComponent>()!.team, 'player');
      expect((await doctor(p)).firstWhere((i) => i.title == 'Logic health').status, HealthStatus.passed);
    });

    test('1. healing or taking all health of the thing it touched has the same check', () async {
      for (final (block, label) in [('act.heal', 'Heal the thing it touched'), ('act.defeat', 'Take all the health of the thing it touched')]) {
        final logic = RowsDoc()
          ..rows.add(EventRow(id: 'r1', event: b('b1', 'event.touched', {'who': {'kind': 'tag', 'value': 'player'}}), actions: [b('b2', block, {'who': 'other'})]));
        final item = (await doctor(touchProject(logic))).firstWhere((i) => i.title == 'Logic health');
        expect(item.status, HealthStatus.warning, reason: block);
        expect(item.details, contains('"$label": nothing tagged "player" has Health (Hero (Main))'));
      }
    });

    test('1. "passed" only when an object was actually checked', () async {
      final logic = RowsDoc()..rows.add(EventRow(id: 'r1', event: b('b1', 'event.frame'), actions: [b('b2', 'act.heal')]));
      final p = EmberProject(id: 'u', name: 'U', renderPipeline: RenderPipelineMode.twoD, defaultSceneName: 'Main');
      p.scripts['Unused.rows'] = logic.toJsonText();
      p.scripts['Unused.rows.ember'] = generate(logic, 'Unused');
      p.scenes['Main'] = EmberScene(name: 'Main')..addEntity(box('Lonely', Vector2.zero()));
      final item = (await doctor(p)).firstWhere((i) => i.title == 'Logic health');
      expect(item.status, HealthStatus.info);
      expect(item.details, isNot(contains('Objects using health blocks have Health')));
    });

    test('7. a hand-edited team that is not text counts as "monster"', () async {
      final p = touchProject(spikeLogic(tag: 'enemy'));
      p.scenes['Main']!
        ..addEntity(box('Slime', Vector2.zero(), tags: {'enemy'}, health: HealthComponent()))
        ..findByName('Spike')!.addComponent(HealthComponent());
      final items = await doctor(p, edit: (content) {
        for (final e in (content['scenes']['Main']['entities'] as List).cast<Map>()) {
          for (final c in (e['components'] as List).cast<Map>()) {
            if (c['type'] == 'Health') (c['data'] as Map)['team'] = 5;
          }
        }
      });
      expect(items.firstWhere((i) => i.title == 'Logic health').details, contains("They're on the same team"));
    });

    test('4. heal and damage ignore amounts that are not finite, and amounts at or below 0', () {
      final h = HealthComponent(maxHealth: 3, invulnerableTime: 0);
      final e = EmberEntity(name: 'E')..addComponent(h);
      expect(e.getComponent<HealthComponent>(), same(h));
      h.heal(-5);
      expect(h.health, 3);
      h.heal(double.nan);
      expect(h.health, 3);
      expect(h.damage(double.nan), isFalse);
      expect(h.damage(double.infinity), isFalse);
      expect(h.damage(-1), isFalse);
      expect(h.health, 3);
      h.damage(1);
      h.heal(double.infinity);
      expect(h.health, 2);
      h.heal(0);
      expect(h.health, 2);
    });

    test('4. from a script: heal(-5) does not drive health to 0 without a death', () {
      scripts.loadAll({'k.ember': 'void onStart() { self.health.heal(-5); }'});
      final e = EmberEntity(name: 'K')
        ..addComponent(Transform2DComponent(position: Vector2.zero()))
        ..addComponent(HealthComponent(destroyOnDeath: false))
        ..addComponent(ScriptComponent(scriptName: 'k.ember'));
      engine.loadScene(EmberScene(name: 'S')..addEntity(e));
      steps(1);
      expect(e.getComponent<HealthComponent>()!.health, 3);
    });

    test('5. "When its health runs out" help does not promise the player always stays', () {
      final help = BlockCatalog.instance.byId('event.dies')!.help!;
      expect(help, contains('Remove On Death'));
      expect(help, isNot(contains('An object tagged player stays')));
    });
  });
}
