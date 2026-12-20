# Visual Logic, Part 1: Foundation and Rows — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Non-coders can give any 2D object "When ___ → Do ___" rows by dragging blocks, in a Logic tab under the game view; Ember turns the rows into ordinary Ember Script that runs the game, proven by rebuilding Flappy Arcade with rows.

**Architecture:** A `.rows` file (versioned JSON) is stored as a text entry in `EmberProject.scripts`. A pure generator turns it into Ember Script: a clean copy is saved as `<name>.rows.ember` in the project (what exports run), and a copy with trace calls is loaded into `EmberScripts` in the editor so rows glow while playing. Objects use logic through a normal `ScriptComponent` pointing at the generated script. Blocks come from one catalog of label template + code template definitions, shared later with the Graph editor (Part 2, separate plan).

**Tech Stack:** Flutter 3.44 / Dart, existing Ember Script runtime (`lib/scripting/`), `flutter_test`.

**Spec:** `docs/superpowers/specs/2026-12-20-visual-logic-design.md`

## Global Constraints

- Commits: author is the user only. **Never add `Co-Authored-By: Claude` or any Claude attribution to commit messages.**
- Visual logic is in charge: the generated script is view-only; hand edits never flow back. "Convert to code" is the only way to code.
- A logic's style is fixed for life (`"style": "rows"` in the file). This plan builds Rows only; the Add → Logic dialog offers only Rows until Part 2 ships.
- 2D only: blocks marked `twoDOnly` can't be dropped on objects without a `Transform2DComponent`; the tray shows them greyed with the label "2D only".
- Copies share logic (Ctrl+D and spawned copies reference the same generated script); "Make unique" splits one off.
- Generation is deterministic: same `.rows` input → byte-identical output.
- Exported games run the clean script (no trace calls). Exporters are not modified.
- Logic edits during Play are kept after Stop; scene-changing actions (Logic values, add-component offers, Make unique, Add → Logic, Convert to code) are disabled during Play with the hint text `Stop to change this`.
- Logic drawer height when the Logic tab is active: at most 70% of the editor body; the game view keeps at least 30% and never less than 180 px.
- File names: `<Object>.rows`, generated `<Object>.rows.ember`; uniqueness by suffix ` 2`, ` 3`… (`Coin.rows`, `Coin 2.rows`).
- Game values file: `game.values` (JSON text entry in `EmberProject.scripts`).
- Styling uses `EmberTheme` only (the brand project restyles later).
- Don't write files through PowerShell `Get-Content`/`Set-Content` (it corrupts non-ASCII); use the editor tools.

## Review Focus

1. **A row refers to something that no longer exists** (deleted game value, renamed tag/object, missing sound): generation must not throw; the block shows a red problem marker and the Doctor lists it — owned by Task 4 (generator test) and Task 11 (Doctor test).
2. **Custom code or a formula with a syntax error:** the last good script keeps running, the problem is shown on the offending block (mapped via the line map), and no exception reaches the UI — Task 4 and Task 6.
3. **A `.rows` file that is corrupt, or from a newer format version:** opening shows "This logic can't be opened (newer version / damaged)" and the file is left untouched; nothing crashes — Task 2.
4. **Two objects with the same name in different scenes both get logic:** files don't collide (`Coin.rows`, `Coin 2.rows`) — Task 6.
5. **An every-frame row with a Wait:** timers don't pile up; actions after the Wait run once per wait period — Task 4.

---

## File Structure

New — runtime side (no Flutter widgets; used by editor and player):
- `lib/scripting/game_values.dart` — game value declarations, parse/serialize `game.values`, apply at Play start and restart.
- `lib/logic/rows_model.dart` — `.rows` data model, JSON, version migration.
- `lib/logic/block_catalog.dart` — `BlockDef`, `SlotDef`, `SlotType`, the friendly v1 blocks, auto blocks from `ScriptApi`.
- `lib/logic/rows_generator.dart` — `.rows` → Ember Script + line map.
- `lib/logic/logic_trace.dart` — `LogicTrace` notifier behind the `logicRan(id)` script global.
- `lib/logic/logic_files.dart` — create/save/sync/make unique/convert; keeps `project.scripts` and `EmberScripts` in step.
- `lib/logic/logic_history.dart` — per-file undo/redo.

New — editor UI:
- `lib/editor/logic/logic_panel.dart` — the Logic tab: header, Rows|Script switch, Game values button, play-lock hints.
- `lib/editor/logic/rows_editor.dart` — rows list, drag targets, reordering, sub-rows, glow.
- `lib/editor/logic/block_chip.dart` — one block with inline slot editors.
- `lib/editor/logic/block_tray.dart` — searchable, categorised, draggable blocks.
- `lib/editor/logic/game_values_dialog.dart` — edit the game values list.

Modified:
- `lib/scripting/script_library.dart` — load `game.values` in `loadAll`; apply in `beginPlay`; new `onRestart()`.
- `lib/core/engine_loop.dart` — `restartScene()` calls `EmberScripts.instance.onRestart()` when the pending restart is applied.
- `lib/scripting/api.dart` — `logicRan(id)` global + `ApiEntry` doc line.
- `lib/editor/panels/bottom_drawer.dart` — 4th tab "Logic", height cap.
- `lib/editor/panels/inspector_panel.dart` — Logic card, Add → Logic.
- `lib/editor/ember_editor_app.dart` — `LogicFiles.syncAll` after `loadAll`; Ctrl+Z routing when the Logic tab has focus.
- `lib/editor/doctor.dart` — logic checks.
- `lib/editor/hub/template_manifest.dart` — new template "Flappy Blocks".

Tests in `test/logic/` and `test/editor/logic/`, plus `test/templates/flappy_blocks_test.dart`.

---

### Task 1: Game values

**Files:**
- Create: `lib/scripting/game_values.dart`
- Modify: `lib/scripting/script_library.dart` (`loadAll`, `beginPlay`, new `onRestart`)
- Modify: `lib/core/engine_loop.dart` (`restartScene`)
- Test: `test/logic/game_values_test.dart`

**Interfaces:**
- Produces:
  - `enum GameValueType { number, text, flag }`
  - `enum GameValueLifetime { resetOnRestart, keepForRun }`
  - `class GameValue { final String name; final GameValueType type; final Object initial; final GameValueLifetime lifetime; Map<String, Object?> toJson(); factory GameValue.fromJson(Map) }`
  - `class GameValues extends ChangeNotifier { static final instance; static const fileName = 'game.values'; List<GameValue> get all; void load(String? json); String toJsonText(); void set(List<GameValue> values); void applyAll(Map<Object?, Object?> data); void applyRestart(Map<Object?, Object?> data); }`
  - `EmberScripts.onRestart()` — calls `GameValues.instance.applyRestart(gameData)`.

- [ ] **Step 1: Write the failing tests**

```dart
test('values are set when Play starts', () {
  EmberScripts.instance.loadAll({'game.values': '[{"name":"score","type":"number","initial":0,"lifetime":"resetOnRestart"},{"name":"lives","type":"number","initial":3,"lifetime":"keepForRun"}]'});
  EmberScripts.instance.beginPlay();
  expect(EmberScripts.instance.gameData['score'], 0);
  expect(EmberScripts.instance.gameData['lives'], 3);
});
test('restart resets only resetOnRestart values', () {
  // after beginPlay: score=7, lives=1, then onRestart()
  expect(gameData['score'], 0);
  expect(gameData['lives'], 1);
});
test('engine.restartScene applies onRestart once the restart happens', () { /* play, set score 5, engine.restartScene(), engine.step() → score 0 */ });
test('level change keeps all values', () { /* engine.switchScene(...) → score unchanged */ });
test('missing or damaged game.values means no values, no throw', () {
  GameValues.instance.load('not json');
  expect(GameValues.instance.all, isEmpty);
});
test('round trip', () { expect(GameValue.fromJson(v.toJson()).toJson(), v.toJson()); });
```

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/logic/game_values_test.dart`
Expected: FAIL — `game_values.dart` doesn't exist.

- [ ] **Step 3: Implement**

`GameValues.load` is called from `EmberScripts.loadAll` with `scripts['game.values']` (it is a non-`.ember` entry, so it's also kept in `_texts` as today). `beginPlay` calls `applyAll(gameData)` right after `gameData.clear()`. In `EmberEngine.restartScene`, wrap the pending closure so it calls `EmberScripts.instance.onRestart()` before `_startRunningScene`; `switchScene` does not.

- [ ] **Step 4: Run to verify they pass**

Run: `flutter test test/logic/game_values_test.dart test/templates/flappy_test.dart`
Expected: PASS (Flappy proves restart still works).

- [ ] **Step 5: Commit**

```bash
git add lib/scripting/game_values.dart lib/scripting/script_library.dart lib/core/engine_loop.dart test/logic/game_values_test.dart
git commit -m "feat(logic): game values with reset-on-restart and keep-for-run lifetimes"
```

---

### Task 2: Rows data model

**Files:**
- Create: `lib/logic/rows_model.dart`
- Test: `test/logic/rows_model_test.dart`

**Interfaces:**
- Produces:
  - `class BlockUse { final String id; final String blockId; final Map<String, Object?> args; }` — `id` is a stable element id (`b1`, `b2`…) unique within the file.
  - `class EventRow { final String id; BlockUse event; List<BlockUse> conditions; bool anyOf; List<BlockUse> actions; List<BlockUse> otherwise; bool enabled; String comment; }` (`otherwise` = the one-level "otherwise" sub-row; empty when unused)
  - `class LogicValue { final String name; final GameValueType type; final Object initial; }` — per-object values, generated as top-level `var`s.
  - `class RowsDoc { static const format = 'ember-rows'; static const currentVersion = 1; final String style = 'rows'; List<LogicValue> values; List<EventRow> rows; int nextId; String newId(String prefix); Map<String, Object?> toJson(); }`
  - `sealed class RowsLoadResult` with `RowsLoaded(RowsDoc doc)` and `RowsUnreadable(String reason)`; `RowsLoadResult RowsDoc.parse(String text)`.
  - `Map<String, Object?> migrateRows(Map<String, Object?> json)` — v1 is identity; the hook exists for later versions.

- [ ] **Step 1: Write the failing tests**

```dart
test('round trip is identical', () => expect(RowsDoc.parse(jsonEncode(doc.toJson())), isA<RowsLoaded>()...));
test('newer version is refused without throwing', () {
  final r = RowsDoc.parse('{"format":"ember-rows","version":99,"style":"rows","rows":[]}');
  expect(r, isA<RowsUnreadable>());
  expect((r as RowsUnreadable).reason, contains('newer version of Ember'));
});
test('damaged JSON is refused', () => expect((RowsDoc.parse('{oops') as RowsUnreadable).reason, contains('damaged')));
test('graph style is refused by the rows loader', () => expect(RowsDoc.parse('{"format":"ember-rows","version":1,"style":"graph","rows":[]}'), isA<RowsUnreadable>()));
test('newId never repeats after load', () { /* parse doc with nextId 5 → newId('b') == 'b5', then 'b6' */ });
```

- [ ] **Step 2: Run to verify they fail** — `flutter test test/logic/rows_model_test.dart` → FAIL (missing file).
- [ ] **Step 3: Implement** the model; unknown block args are preserved verbatim through round trip.
- [ ] **Step 4: Run to verify they pass** — same command → PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat(logic): versioned .rows data model"`

---

### Task 3: Block catalog

**Files:**
- Create: `lib/logic/block_catalog.dart`
- Test: `test/logic/block_catalog_test.dart`

**Interfaces:**
- Consumes: `ScriptApi.entries` (`lib/scripting/api.dart`), `GameValues.instance`.
- Produces:
  - `enum BlockKind { event, condition, action, value, flow }` (`flow` unused until Part 2)
  - `enum SlotType { number, text, flag, color, key, action, sound, animationClip, tag, entityFilter, entityName, spawnTemplate, gameValue, logicValue, expression, code }`
  - `class SlotDef { final String name; final SlotType type; final Object? defaultValue; }`
  - `class BlockDef { final String id; final BlockKind kind; final String category; final String icon; final String label; final String code; final List<SlotDef> slots; final String? callback; final List<String> requires; final bool twoDOnly; final bool needsDt; final bool auto; }`
    - `label` uses `{slot}` placeholders; `code` uses `{slot}` placeholders replaced by each slot's rendered code (Task 4).
    - `callback` (events only): the Ember Script callback signature it lives in, e.g. `onUpdate(dt)`.
    - `requires`: component type names the object must have (e.g. `SpriteAnimatorComponent`).
  - `class BlockCatalog { static final BlockCatalog instance; BlockDef? byId(String id); List<BlockDef> get friendly; List<BlockDef> get auto; List<BlockDef> forObject(EmberEntity e); }`

**The v1 friendly blocks** (ids and code templates are fixed by this plan; labels may be reworded for clarity):

| id | kind | label | callback / code |
|---|---|---|---|
| `event.start` | event | When the game starts | `onStart()` |
| `event.frame` | event | Every frame | `onUpdate(dt)` |
| `event.every` | event | Every {seconds} seconds | `onUpdate(dt)` + generated accumulator |
| `event.action` | event | When {action} is pressed | `onUpdate(dt)` + `Input.actionPressed({action})` |
| `event.key` | event | When key {key} is pressed | `onUpdate(dt)` + `Input.pressed({key})` |
| `event.click` | event | When the screen is clicked or tapped | `onUpdate(dt)` + `Input.click` |
| `event.touched` (2D only) | event | When touched by {who:entityFilter} | `onTriggerEnter(other)` + filter |
| `event.reaches` | event | When {value} reaches {target} | `onUpdate(dt)` + edge-detect var |
| `event.damaged` | event | When damaged | `onDamaged(amount, source)` |
| `event.dies` | event | When it dies | `onDeath(killer)` |
| `event.button` | event | When UI button {name} is pressed | `onUIAction(action)` + `action == {name}` |
| `cond.compare` | condition | {a} {op} {b} | `{a} {op} {b}` (op ∈ `== != < <= > >=`) |
| `cond.chance` | condition | {percent}% chance | `chance({percent} / 100)` |
| `cond.tagged` | condition | {who} has tag {tag} | `{who}.hasTag({tag})` |
| `cond.grounded` (2D only, requires CharacterController2DComponent) | condition | Is on the ground | `self.controller.grounded` |
| `act.set` | action | Set {target} to {value} | `{target} = {value};` |
| `act.add` | action | Add {amount} to {target} | `{target} += {amount};` |
| `act.addPerSecond` | action (needsDt) | Change {target} by {amount} per second | `{target} += {amount} * dt;` |
| `act.move` (needsDt) | action | Move {x}, {y} pixels per second | `self.x += {x} * dt; self.y += {y} * dt;` |
| `act.setPos` | action | Set position to {x}, {y} | `self.x = {x}; self.y = {y};` |
| `act.text` | action | Set text of {entityName} to {text} | `setText({entityName}, {text});` |
| `act.sound` | action | Play sound {sound} at volume {volume} | `playSound({sound}, volume: {volume});` |
| `act.anim` (requires SpriteAnimatorComponent) | action | Play animation {clip} | `self.animator.play({clip});` |
| `act.spawn` | action | Spawn {template} at {x}, {y} | `spawn({template}, vec({x}, {y}));` |
| `act.destroy` | action | Destroy {who} | `destroy({who});` |
| `act.restart` | action | Restart the game | `restart();` |
| `act.level` | action | Go to level {level} | `loadLevel({level});` |
| `act.save` | action | Save {value} as {key} | `saveValue({key}, {value});` |
| `act.wait` | action | Wait {seconds} seconds (mode: ignore / restart) | special — Task 4 |
| `act.code` | action | Custom code {code} | `{code}` verbatim |
| `val.random` | value | Random number from {a} to {b} | `randomRange({a}, {b})` |
| `val.saved` | value | Saved {key} (or {fallback}) | `loadValue({key}, {fallback})` |
| `val.selfX` / `val.selfY` | value | My x / My y | `self.x` / `self.y` |

Auto blocks: one action/value block per non-callback `ScriptApi` entry with owner `''` (globals), excluding `logicRan`, id `auto.<name>`, label = signature, category `All of Ember Script`, code = `<name>(<args as typed expression slots>)`.

- [ ] **Step 1: Write the failing tests**

```dart
test('every friendly block compiles with its default slot values', () {
  for (final b in BlockCatalog.instance.friendly.where((b) => b.id != 'act.wait')) {
    final src = wrapForCheck(b); // puts the rendered code in a callback that has dt and other
    expect(EmberScripts.check('t.ember', src), isNull, reason: b.id);
  }
});
test('ids are unique', () => expect(ids.toSet().length, ids.length));
test('auto blocks cover every global API entry', () {
  final globals = ScriptApi.globals.where((e) => e.name != 'logicRan').map((e) => 'auto.${e.name}').toSet();
  expect(BlockCatalog.instance.auto.map((b) => b.id).toSet(), containsAll(globals));
});
test('forObject hides blocks whose component is missing and marks 2D-only on 3D objects', () {
  // 3D entity: event.touched present but twoDOnly; act.anim absent without SpriteAnimator
});
```

- [ ] **Step 2: Run to verify they fail** — `flutter test test/logic/block_catalog_test.dart` → FAIL.
- [ ] **Step 3: Implement** the catalog; slot rendering (`renderSlot(SlotDef, Object? value) → String`) lives in Task 4, so the test helper here renders defaults with a minimal local quoting rule (strings quoted, numbers as-is).
- [ ] **Step 4: Run to verify they pass.**
- [ ] **Step 5: Commit** — `git commit -m "feat(logic): block catalog with v1 friendly blocks and auto API blocks"`

---

### Task 4: Rows generator

**Files:**
- Create: `lib/logic/rows_generator.dart`
- Test: `test/logic/rows_generator_test.dart`, goldens in `test/logic/goldens/*.ember`

**Interfaces:**
- Consumes: `RowsDoc`, `BlockCatalog`, `GameValues`.
- Produces:
  - `class GeneratedScript { final String source; final Map<int, String> lineToElement; final List<GenerationProblem> problems; }`
  - `class GenerationProblem { final String elementId; final String message; }`
  - `GeneratedScript generateRows(RowsDoc doc, {required String logicName, bool trace = false, BlockCatalog? catalog})`
  - `String renderSlot(SlotDef slot, Object? value)` — strings → Ember string literal (escaped); `gameValue` → `Game.data.<name>`; `logicValue` → `<name>`; `entityFilter` `{kind: tag|name|any, value}` → `other.hasTag("x")` / `other.name == "x"` / `true`; `who` values `self` / `other`; `expression` → the formula text.

**Rules the code must follow:**
- Header comment: `// Generated by Ember from <logicName>. Edit it in the Logic tab.`
- Logic values → top-level `var <name> = <initial>;` in declaration order.
- Rows grouped by callback, in this callback order: `onStart`, `onUpdate`, `onTriggerEnter`, `onDamaged`, `onDeath`, `onUIAction`; within a callback, rows in file order. Each row begins with `// Row N: <label of its event>` (N = 1-based position in the file).
- Disabled rows are skipped (their row numbers still count).
- Conditions join with `&&` (or `||` when `anyOf`); event guards (`Input.click`, filters) come first. `otherwise` actions go in `else`.
- With `trace: true`, each row's first statement inside its guard is `logicRan("<rowId>");`, and each action is preceded by `logicRan("<actionId>");`. With `trace: false` there are no `logicRan` calls.
- `event.every`: a private `var _every_<rowId> = 0.0;`; increments by `dt`; fires and subtracts `seconds` when ≥ `seconds`.
- `event.reaches`: a private `var _was_<rowId> = false;`; fires when the comparison becomes true.
- `act.wait`: the actions after it in the same row go into `after(<seconds>, () { ... });`. Mode **ignore** (default): a private `var _wait_<id> = false;` — skip when already waiting, set true before `after`, false inside it. Mode **restart**: keep the timer handle returned by `after` in `_wait_<id>` and cancel it before starting again (if `after` doesn't return a cancellable handle today, add `cancel()` to the timer object in `api.dart` in this task).
- `needsDt` blocks under a non-frame event produce a `GenerationProblem` ("…only works in Every frame / key / click rows") and are left out.
- A slot referring to a missing game value, logic value or unknown block id produces a `GenerationProblem` on that element and the element is left out; generation never throws.
- `lineToElement` maps each output line that came from a row/action to its element id.

- [ ] **Step 1: Write the failing tests**

```dart
test('coin rows match the golden', () {
  expect(generateRows(coinDoc, logicName: 'Coin').source, File('test/logic/goldens/coin.ember').readAsStringSync());
});
test('deterministic', () => expect(generateRows(d, logicName: 'X').source, generateRows(d, logicName: 'X').source));
test('trace only when asked', () {
  expect(generateRows(coinDoc, logicName: 'Coin').source, isNot(contains('logicRan')));
  expect(generateRows(coinDoc, logicName: 'Coin', trace: true).source, contains('logicRan("r1")'));
});
test('generated code compiles', () => expect(EmberScripts.check('c.ember', generateRows(coinDoc, logicName: 'Coin').source), isNull));
test('missing game value → problem on the block, no throw', () {
  final g = generateRows(docUsing('ghost'), logicName: 'X');
  expect(g.problems.single.elementId, 'b3');
  expect(EmberScripts.check('x.ember', g.source), isNull);
});
test('every-frame Wait (ignore) runs the delayed actions once per period', () {
  // run a scene with: Every frame → Add 1 to n; Wait 1; Add 1 to m. Step 120 frames at 60fps.
  expect(m, 2);
});
test('Wait (restart) only fires after the triggers stop', () { /* key held 1s then released, Wait 0.5 → fires once */ });
test('coin runtime: touching the player adds score, plays sound, destroys coin', () { /* scene with Player tag + Coin, step until overlap */ });
test('line map points back to the row', () { /* line of `Game.data.score += 1;` → 'b2' */ });
```

Golden `coin.ember` (write it once from the first passing run, review it by eye for readability, then commit): rows = *When touched by tag player → Add 1 to score; Play sound coin at 0.6; Destroy self* and *Every frame, My distance… (expression) < 60 → Move toward…* using `act.code` for the move.

- [ ] **Step 2: Run to verify they fail** — `flutter test test/logic/rows_generator_test.dart` → FAIL.
- [ ] **Step 3: Implement** the generator per the rules above.
- [ ] **Step 4: Run to verify they pass.**
- [ ] **Step 5: Commit** — `git commit -m "feat(logic): rows to Ember Script generator with waits, trace and line map"`

---

### Task 5: Glow trace

**Files:**
- Create: `lib/logic/logic_trace.dart`
- Modify: `lib/scripting/api.dart` (global `logicRan`, `ApiEntry` doc: `('logicRan(id)', 'Used by Logic rows to light up while playing; does nothing in exported games.')`)
- Test: `test/logic/logic_trace_test.dart`

**Interfaces:**
- Produces: `class LogicTrace extends ChangeNotifier { static final instance; void ran(String file, String elementId); bool isLit(String file, String elementId); Duration glow = const Duration(milliseconds: 350); bool enabled; }`
  - `logicRan(id)` resolves the file from `EmberScripts.instance.current?.file`.
  - Rate limit: an element already lit is not re-notified until its glow ends (an every-frame row pulses ~3×/s, not 60×/s).
  - `enabled` false (player builds, tests by default) → `ran` returns immediately.

- [ ] **Step 1: Failing tests** — `ran` lights then unlights after `glow` (use `fakeAsync`); 60 calls in one second notify ≤ 3 times; disabled → no notifications.
- [ ] **Step 2: Verify fail.** `flutter test test/logic/logic_trace_test.dart`
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Verify pass.**
- [ ] **Step 5: Commit** — `git commit -m "feat(logic): logicRan trace with rate-limited glow"`

---

### Task 6: Logic files (create, save, sync, share, make unique, convert)

**Files:**
- Create: `lib/logic/logic_files.dart`
- Modify: `lib/editor/ember_editor_app.dart` (call `LogicFiles.syncAll(project)` right after every `EmberScripts.instance.loadAll(...)`)
- Test: `test/logic/logic_files_test.dart`

**Interfaces:**
- Consumes: `RowsDoc`, `generateRows`, `EmberScripts`, `EmberProject` (`project.scripts`, `project.scenes`).
- Produces (all static on `class LogicFiles`):
  - `static bool isLogicScript(String scriptName)` — ends with `.rows.ember`
  - `static String logicFileOf(String scriptName)` / `static String scriptOf(String logicFile)`
  - `static String create(EmberProject p, String objectName)` → new unique `.rows` name with an empty `RowsDoc`, saved
  - `static List<GenerationProblem> save(EmberProject p, String logicFile, RowsDoc doc)` — writes JSON to `p.scripts[logicFile]`, clean source to `p.scripts[scriptOf(logicFile)]`, traced source via `EmberScripts.instance.update(...)`; if the traced source fails to compile, the previous program keeps running and the compile error is returned as a problem on the element from `lineToElement`
  - `static void syncAll(EmberProject p)` — for every `.rows` entry, regenerate and load the traced script
  - `static ScriptComponent attach(EmberEntity e, String logicFile)`
  - `static EmberEntity ensureGameObject(EmberScene scene)` — returns the scene's entity tagged `game`, creating an empty one named `Game` (tag `game`, no transform) if there is none
  - `static String makeUnique(EmberProject p, EmberEntity e, ScriptComponent c)` — copies the file to a new unique name, repoints only `c`
  - `static String convertToCode(EmberProject p, String logicFile)` — writes `<Object>.ember` (clean source, unique name), repoints every `ScriptComponent` in **all** `p.scenes` and the open scene, removes the `.rows` and `.rows.ember` entries, writes the original `.rows` JSON to the project's recovery folder (`ProjectStorage` recovery dir, file `<logicFile>.<timestamp>.bak`), returns the new script name

- [ ] **Step 1: Failing tests**

```dart
test('names are unique across scenes', () {
  expect(LogicFiles.create(p, 'Coin'), 'Coin.rows');
  expect(LogicFiles.create(p, 'Coin'), 'Coin 2.rows');
});
test('save writes clean script to the project and traced one to the runtime', () {
  expect(p.scripts['Coin.rows.ember'], isNot(contains('logicRan')));
  expect(EmberScripts.instance.source('Coin.rows.ember'), contains('logicRan'));
});
test('ensureGameObject creates once, then reuses', () {
  final a = LogicFiles.ensureGameObject(scene), b = LogicFiles.ensureGameObject(scene);
  expect(identical(a, b), isTrue);
  expect(a.tags, contains('game'));
});
test('Ctrl+D copies share the logic', () { final copy = coin.clone(); expect(scriptName(copy), 'Coin.rows.ember'); });
test('make unique splits one copy off', () { /* only that component repointed to Coin 2.rows.ember */ });
test('convert to code repoints objects in every scene and keeps a backup', () { ... });
test('bad custom code keeps the last good program running', () { /* save good, save bad → problems non-empty, running behaviour unchanged */ });
test('edits while playing hot-reload and survive stop', () { /* engine.play(); save change; engine.stop(); p.scripts has the change */ });
```

- [ ] **Step 2: Verify fail.** `flutter test test/logic/logic_files_test.dart`
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Verify pass.**
- [ ] **Step 5: Commit** — `git commit -m "feat(logic): logic files with sharing, make unique and convert to code"`

---

### Task 7: Logic undo history

**Files:**
- Create: `lib/logic/logic_history.dart`
- Test: `test/logic/logic_history_test.dart`

**Interfaces:**
- Produces: `class LogicHistory { static final instance; void record(String logicFile, String json); String? undo(String logicFile); String? redo(String logicFile); bool canUndo(String logicFile); bool canRedo(String logicFile); void clear(); int limit = 100; }`
  - Project-level, one stack per file, survives scene changes and Play/Stop; `record` with JSON equal to the top is ignored; a new `record` after an undo clears redo.

- [ ] **Step 1: Failing tests** — undo/redo sequence; duplicate record ignored; limit 100 drops oldest; stacks independent per file; stays after `engine.play(); engine.stop();`.
- [ ] **Step 2: Verify fail.** `flutter test test/logic/logic_history_test.dart`
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Verify pass.**
- [ ] **Step 5: Commit** — `git commit -m "feat(logic): per-file undo history for logic"`

---

### Task 8: Block chip and tray

**Files:**
- Create: `lib/editor/logic/block_chip.dart`, `lib/editor/logic/block_tray.dart`
- Test: `test/editor/logic/block_widgets_test.dart`

**Interfaces:**
- Consumes: `BlockCatalog`, `BlockUse`, `SlotDef`, `LogicTrace`, `GameValues`.
- Produces:
  - `class BlockDragData { final String blockId; }` — payload of tray drags
  - `class BlockChip extends StatelessWidget { BlockChip({required BlockUse use, required String logicFile, required bool readOnly, required ValueChanged<BlockUse> onChanged, VoidCallback? onRemove, String? problem}) }` — renders the label with each slot as a pill; tapping a pill opens an inline editor by `SlotType` (number → `ScrubbableField`; text/expression/code → text field, expression/code validated live with `EmberScripts.check`; gameValue/logicValue/tag/sound/animationClip/entityName/spawnTemplate/action/key → dropdown filled from the project/scene); lit border (`EmberTheme.accentAmber`) when `LogicTrace.isLit`; red outline + tooltip when `problem` is set.
  - `class BlockTray extends StatefulWidget { BlockTray({required EmberEntity? target}) }` — search field, categories, `Draggable<BlockDragData>` chips; `twoDOnly` blocks on a non-2D target are greyed with "2D only" and not draggable; auto blocks under "All of Ember Script".

- [ ] **Step 1: Failing widget tests** — chip shows `Add 1 to score`; editing the number pill to 5 calls `onChanged` with args `amount: 5`; invalid expression shows the error and doesn't call `onChanged`; tray search "sound" shows `act.sound`; on a 3D entity `event.touched` is shown with "2D only" and isn't a `Draggable`.
- [ ] **Step 2: Verify fail.** `flutter test test/editor/logic/block_widgets_test.dart`
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Verify pass.**
- [ ] **Step 5: Commit** — `git commit -m "feat(editor): logic block chips and draggable block tray"`

---

### Task 9: Rows editor

**Files:**
- Create: `lib/editor/logic/rows_editor.dart`
- Test: `test/editor/logic/rows_editor_test.dart`

**Interfaces:**
- Consumes: `BlockChip`, `BlockTray`/`BlockDragData`, `RowsDoc`, `LogicHistory`.
- Produces: `class RowsEditor extends StatefulWidget { RowsEditor({required String logicFile, required RowsDoc doc, required ValueChanged<RowsDoc> onChanged, required bool readOnly, Map<String, String> problems = const {}}) }`
  - Each row: **When** column (event + conditions + "+ condition", an "Any of" toggle when ≥ 2 conditions) and **Do** column (actions + "+ action"), an "Otherwise" sub-row toggle, row menu (disable, comment, delete, duplicate).
  - Drop targets: event slot accepts only `event` blocks (dropping replaces); conditions area only `condition`; actions/otherwise only `action`; a drop of a block whose `requires` the object lacks shows a snack bar "Needs <Component>. Add it?" with an Add button — disabled during Play (hint `Stop to change this`).
  - Reorder actions within a row and rows within the list by drag (`ReorderableListView`).
  - "+ New event row" at the end; dropping an event block on it creates a row.
  - Every change calls `onChanged` with the new doc (the panel records history and saves).

- [ ] **Step 1: Failing widget tests** — drag `act.sound` from tray into row 1's Do column → doc row 1 has it; drop an action on the When column is rejected; reorder two rows; toggle disable greys the row and sets `enabled: false`; drop `act.anim` on an object without SpriteAnimator shows the "Needs" snack bar.
- [ ] **Step 2: Verify fail.** `flutter test test/editor/logic/rows_editor_test.dart`
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Verify pass.**
- [ ] **Step 5: Commit** — `git commit -m "feat(editor): rows editor with drag and drop"`

---

### Task 10: Logic tab, Inspector integration and game values dialog

**Files:**
- Create: `lib/editor/logic/logic_panel.dart`, `lib/editor/logic/game_values_dialog.dart`
- Modify: `lib/editor/panels/bottom_drawer.dart` (tab length 3 → 4, tab `Logic` with `Icons.account_tree_outlined`; when the Logic tab is active clamp `_height` to `min(0.7 * available, available - max(0.3 * available, 180))`, same for double-click maximise)
- Modify: `lib/editor/panels/inspector_panel.dart` (Logic card; Add menu item `Logic`)
- Modify: `lib/editor/ember_editor_app.dart` (Ctrl+Z / Ctrl+Y go to `LogicHistory` while the Logic panel has focus; Add → Logic opens the drawer on the Logic tab)
- Test: `test/editor/logic/logic_panel_test.dart`

**Interfaces:**
- Consumes: everything above.
- Produces:
  - `class LogicPanel extends StatefulWidget { LogicPanel({required EmberEngine engine, required EmberProject? project}) }` — follows `engine.selectedEntity`; header: object name, logic file dropdown (when the object has several logics), `Rows` style badge, switch `[Rows] | [Script]`, `Game values` button, `Game rules` button (selects `LogicFiles.ensureGameObject(scene)` and shows its logic; disabled during Play when it would create the object). A `.rows` file that `RowsDoc.parse` refuses shows "This logic can't be opened" with the reason, and nothing is saved over it. Script view: generated clean source, read-only, monospace (`EmberTheme.codeStyle`), with `Convert to code` button (confirm dialog text: "Turn this logic into an Ember Script you edit by hand? The rows will be removed. A backup is kept."). Empty state when the object has no logic: "This object has no logic yet" + `Add logic` button. While playing: all scene-changing buttons disabled with tooltip `Stop to change this`; rows remain editable; a one-line hint "New 'When the game starts' rows run on the next Play" appears when such a row was changed during Play.
  - Inspector: a `ScriptComponent` whose `LogicFiles.isLogicScript(scriptName)` renders as a **Logic** card (title = logic file without `.rows`, `Open logic` button, its `vars` fields as today, `Make unique` when another object shares it). Add menu → `Logic` → dialog "New logic (Rows)" / "Use existing logic" (list of `.rows` files).
  - `GameValuesDialog` — table of name / type / starting value / lifetime ("Reset on restart" / "Keep for the whole run"), add/remove rows, validation: names are identifiers and unique.

- [ ] **Step 1: Failing widget tests** — selecting an object with logic shows its rows; switch to Script shows text without `logicRan` and a `Convert to code` button; during Play the `Make unique` button is disabled and has tooltip `Stop to change this`; drawer height with Logic active never leaves the viewport under 180 px at a 600 px editor body; Ctrl+Z in the panel undoes the last row edit; Add → Logic on a fresh object creates `<Name>.rows` and opens the Logic tab; game values dialog rejects a duplicate name; a damaged `.rows` shows "This logic can't be opened" and its `project.scripts` entry is unchanged after interacting with the panel.
- [ ] **Step 2: Verify fail.** `flutter test test/editor/logic/logic_panel_test.dart`
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Verify pass** — also run `flutter test test/editor` (existing editor tests must still pass; `bottom_drawer` tab count changed).
- [ ] **Step 5: Commit** — `git commit -m "feat(editor): Logic tab beside the game view, Logic card and game values"`

---

### Task 11: Doctor checks

**Files:**
- Modify: `lib/editor/doctor.dart`
- Test: add to `test/editor/doctor_panel_test.dart`

**Interfaces:**
- Consumes: `RowsDoc.parse`, `generateRows` (its `problems`), `LogicFiles`.
- Produces: Doctor findings (existing finding type), one per:
  - `.rows` file that can't be opened (damaged / newer version)
  - generation problems (missing game value, logic value, tag never used in any scene, sound not in assets, animation clip not on the object, spawn template not in the scene)
  - a block whose `requires` component is missing on an object using the logic
  - `.rows` whose `.rows.ember` is missing or differs from a fresh clean generation (stale)

- [ ] **Step 1: Failing tests** — one per finding above, each asserting the finding's message names the logic file and the row number.
- [ ] **Step 2: Verify fail.** `flutter test test/editor/doctor_panel_test.dart`
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Verify pass.**
- [ ] **Step 5: Commit** — `git commit -m "feat(doctor): checks for logic files"`

---

### Task 12: Proof — Flappy Blocks template

The Flappy Arcade rebuild ships as the beginner template **"Flappy Blocks"**, so it is both the proof and the "built only with blocks" starter (no new art needed).

**Files:**
- Create: `lib/templates/flappy_blocks.dart` — `Map<String, String> flappyBlocksFiles()` returning `game.values` + `.rows` files (+ their generated `.rows.ember`), and `EmberScene buildFlappyBlocksScene()` (the Flappy scene from `buildFlappyScene()` with each object's `ScriptComponent` pointed at its `.rows.ember`, and a `SpriteAnimatorComponent` on the Bird for the wing flap)
- Modify: `lib/editor/hub/template_manifest.dart` — new template entry "Flappy Blocks", tags `['2D', 'No code', 'Beginner', 'Arcade']`, description: "Flappy Arcade built entirely with Logic rows, no code. Open any object's Logic tab to see how it works."
- Test: `test/templates/flappy_blocks_test.dart`

**Content:** game values `state` (text, `"ready"`, reset on restart), `score` (number, 0, reset on restart). Logics: `Game.rows`, `Bird.rows`, `Pipe.rows`, `Scroller.rows`, `Cloud.rows`, mirroring `lib/templates/flappy_scripts.dart` behaviour. **At most one `Custom code` block in the whole template**, used only for the bird's nose tilt.

- [ ] **Step 1: Failing tests** — port the scenarios from `test/templates/flappy_test.dart` (ready state hover, first flap starts the game and spawns pipes after ~0.9 s, passing a gap adds 1 to score and sets ScoreText, hitting a pipe or the ground shows GAME OVER with best score saved, restart after 0.8 s sets score back to 0 and state to ready), plus: the template's files contain ≤ 1 `act.code` block; every `.rows.ember` equals a fresh clean generation; all generated scripts compile.
- [ ] **Step 2: Verify fail.** `flutter test test/templates/flappy_blocks_test.dart`
- [ ] **Step 3: Implement** the rows (add a friendly block to the catalog if a gap appears, with its compile test in Task 3's test file, rather than more custom code).
- [ ] **Step 4: Verify pass**, then the whole suite and the analyzer:

Run: `flutter test` → all tests pass (405 before this plan + the new ones).
Run: `flutter analyze` → `No issues found!`

- [ ] **Step 5: Commit** — `git commit -m "feat(templates): Flappy Blocks, Flappy Arcade built only with Logic rows"`

---

### Task 13: Hands-on check in the running editor

- [ ] **Step 1:** `flutter run -d chrome -t lib/main_editor.dart` (Windows desktop is blocked on the Visual Studio repair). New project from **Flappy Blocks**.
- [ ] **Step 2:** Select Bird → Logic tab shows its rows; press Play → rows glow when the bird flaps / scores; change the flap strength during Play → takes effect immediately; Stop → change still there.
- [ ] **Step 3:** Ctrl+D a cloud, edit one cloud's speed row → both change; Make unique on one → only it changes.
- [ ] **Step 4:** Convert `Cloud.rows` to code → Script workspace opens `Cloud.ember`; clouds still move.
- [ ] **Step 5:** Export the web build (existing Export dialog) and play it: same game, and `logicRan` is absent from the exported scripts (`grep -r logicRan <export dir>` finds nothing).
- [ ] **Step 6:** Note any problems found as new tasks before calling the plan done.
