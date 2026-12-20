# Visual Logic: Rows and Graphs — Design

*Date: 2026-12-20. Status: design for review.*

## Why

Ember Engine is being made into a product people buy. Today every bit of game logic has to be typed in Ember Script, which shuts out the many people who want to make games without coding. Visual Logic lets them build behaviour by dragging blocks, while keeping a path to real code: everything they build becomes ordinary Ember Script they can read and, when ready, take over.

This is the first of three projects agreed on 2026-12-20. The other two — a brand and animated look, and first-run ease of use (welcome flow, guided tutorial, drag assets/components into the scene) — come after and are out of scope here.

## Who it's for

- **Rows** — beginners and non-coders. Reads like sentences: "When touched by Player → add 1 to Score, play sound, destroy this coin."
- **Graph** — non-coders who outgrow Rows and want Blueprint-style power: boxes and wires, branches, loops, waits, values passed along wires.

## Decisions made by the user

1. Two visual styles: **event Rows** and a **node Graph**.
2. Both **generate Ember Script**; the existing script system runs the game.
3. **The visual version is in charge.** The generated script is view-only. Users can type snippets in a "Custom code" block. "Convert to code" turns the logic into a normal `.ember` script permanently (the visual version is dropped). Hand edits to code never flow back into the visual views.
4. The logic editor opens **beside the game view**, so users can press Play and watch it react while editing.
5. Logic lives **on each object** (not one level-wide list).
6. **A piece of logic is Rows or Graph for life.** The style is chosen when it's created; there is no switching between them. This lets each style play to its strengths: Rows stays simple, Graph is free-form (merges, loops back, etc.).
7. **2D only in the first version.** Touch and collision events exist only in 2D physics today. On 3D objects, the blocks that already work (moving, timers, sounds, values, Custom code) are available. Touch and collision blocks are shown as "2D only" and can't be dropped. Adding 3D touch events (needed by Ember Rush, Arena and similar games) is the next step after this project.
8. **Copies share their logic,** with "Make unique" to split one off (see Files and attachment).

## Goals

- A non-coder can make objects behave (move, collide, score, spawn, animate, play sounds, change level) without typing code.
- Every visual logic produces readable Ember Script the user can view at any time.
- While the game plays in the editor, the row or node that just ran **glows**, so users see cause and effect.
- New capabilities added to Ember Script become available as blocks with little extra work.
- Exported games need no changes: they run the generated script.

## Non-goals (first version)

- Converting the existing templates' hand-written scripts into Rows or Graphs.
- Round-tripping: code edits never update the visual logic.
- Switching a logic between Rows and Graph.
- The brand/look project and the ease-of-use project.
- Multiplayer/networking blocks (online multiplayer is still undecided).
- 3D touch and collision events (next step after this project).

## Anti-goals (failure even if it "works")

- Generated script that is unreadable or that a user couldn't learn from.
- The visual logic and the script that actually runs ever disagreeing.
- Rows growing so many options that it stops feeling simple — complexity belongs in Graph.
- Visual logic that silently breaks when opened in a newer Ember version (files must be versioned and migrated).

## Constraints from the existing engine

- Scripts are project-level files: `EmberProject.scripts` is a map of filename → source (`lib/editor/hub/project_manifest.dart`), compiled by `EmberScripts` (`lib/scripting/script_library.dart`) and attached to entities by `ScriptComponent` (`lib/core/game_script.dart`), which references a script **by name** and holds per-entity Inspector values (`vars`).
- Ember Script top-level `var`s show up in the Inspector per entity.
- The script API is documented in `ScriptApi.entries` (`lib/scripting/api.dart`): owner, category, signature, doc, and an `isCallback` flag for events (`onStart`, `onUpdate`, `onTriggerEnter`, `onHit`, `onDamaged`, `onDeath`, `onUIAction`, `onInteract`, `onTileTouch`, …).
- Timers exist: `after(seconds, fn)` and `every(seconds, fn)` — the basis for "Wait" and "Every N seconds".
- Game-wide values: `Game.data` is a shared map (`EmberScripts.gameData`), cleared on reset.
- Entities are copied with `clone()` (components cloned); spawning copies a template entity.
- The bottom drawer (`lib/editor/panels/bottom_drawer.dart`) has tabs (Console, Asset Browser, Tilemap Palette), resizes by dragging its top edge, and maximises on double-click.
- Undo works by snapshotting the scene once edits settle (`lib/editor/history.dart`).

## Approaches considered

1. **Visual logic saved as data → generated into Ember Script → run by the existing script system.** *(Chosen.)* Export, Inspector values, the Script tab and "Convert to code" all fall out naturally; the Script tab shows exactly what runs.
2. **A separate runtime that executes Rows/Graphs directly.** Would make the glow slightly easier, but the Script tab would show a copy, not what runs — breaking the "learn real code" path — and Ember would have two ways to run logic to maintain.
3. **Generate Dart.** Needs a rebuild to run and breaks exports. Rejected.

## Design

### Files and attachment

- Each visual logic is a project file: `name.rows` or `name.graph`, holding versioned JSON (`{"format": "ember-rows", "version": 1, ...}`).
- Generating it produces `name.rows.ember` / `name.graph.ember` — an ordinary Ember Script, stored with the project's scripts, marked as generated (header comment and a flag) so the Script workspace opens it view-only.
- An object uses a logic through a normal `ScriptComponent` pointing at the generated script. The Inspector shows it as a **Logic** card (with "Open logic" and the logic's values) rather than a raw Script card.
- **Copies share their logic** (Ctrl+D and spawned copies). Edit one coin's rows and every coin changes. The Logic card offers **"Make unique"** to split off a copy for just this object. *(Decided by the user, 2026-12-20.)*
- Logic values (e.g. a coin's speed) are generated as top-level `var`s, so they appear per object in the Inspector exactly like script values today.

### Several logics per object *(Claude's call)*

- An object may carry several logics, and logics alongside hand-written scripts (entities already allow several `ScriptComponent`s).
- "Add → Logic" offers **New logic** (Rows or Graph) or **Use existing logic** (pick from the project's logic files), so one logic can drive unrelated objects too.
- New files are named after the object and made unique (`Coin.rows`, `Coin 2.rows`) so objects with the same name in different scenes don't collide.
- When an object has more than one logic, the Logic tab header shows a dropdown to pick which one to edit.

### Game-wide rules and values

- **"Game" object:** a regular entity (created on demand, tagged `game`) whose logic holds game-wide rules: start of level, score reaching a target, game over, level change. Each scene that needs game-wide rules has its own Game object; game values are shared across all of them.
- **Game values** (Score, Lives, Coins…) are declared once per project in a "Game values" list (name, type, starting value, and a lifetime) and generate to `Game.data.<name>`. Any block that takes a value can pick them from a dropdown.
- **Lifetime** *(Claude's call)*: in the real engine `Game.data` is emptied only when Play starts and is kept across level changes and `restart()`. So each game value gets one setting:
  - **Reset on restart** (default; right for Score): set to its starting value when Play starts and on every restart, and kept across level changes.
  - **Keep for the whole run** (right for Lives, unlocked items): set only when Play starts.
  - Generated code writes the starting values from a single engine-level initialiser that runs at Play start and on restart. They are not written in the Game object's `onStart`, which runs again on every scene load.
- The Flappy proof keeps its score as a game value with "Reset on restart", so restart sets it back to 0 as today.

### The block catalog (shared by both styles)

One catalog defines every block once:

- **Kind:** event, condition, action, value (expression), and — Graph only — flow (branch, loop, wait, sequence).
- **Label template** with typed slots: `Add {amount:number} to {target:gameValue}`.
- **Code template**: `Game.data.{target} += {amount};`
- **Category and icon** for the tray; **which entity types it applies to** (e.g. "Play animation" only if the object has a Sprite Animator), so trays show what makes sense.
- **Required components**: if a block needs one the object lacks (e.g. "Jump" needs a Character Controller), dropping it offers to add the component.

Slot types: number, text, boolean, color, key/button, sound asset, sprite/animation clip, tag, entity reference (self / other / by tag / nearest with tag), game value, logic value, and "expression" (a value block or a small typed formula).

Sources:
- **Hand-written friendly blocks** for the common verbs (move, jump, spawn, destroy, play sound, play animation, set text, change level, damage/heal, shake camera, wait…). These carry the plain-language labels.
- **Auto blocks from `ScriptApi.entries`** for full coverage, shown in an "All of Ember Script" section with the doc text as the label. When a new API entry is added, it appears here automatically; promoting it to a friendly block is a catalog edit.
- **Events** come from the `isCallback` entries, plus friendly events built on top: "Touched by {tag}" (from `onTriggerEnter`/hit), "Key pressed {key}", "Every {n} seconds", "Value {x} reaches {n}", "Clicked/tapped".
- **Custom code** block in both styles: a single-line or multi-line snippet inserted verbatim, compiled with the rest so errors show in the Problems list against the block.

### Rows editor

- A list of **event rows**: left side **When** (one event + zero or more conditions, AND-ed; an "any of" group for OR), right side **Do** (ordered actions).
- **Sub-rows** under a row for "otherwise" and nested conditions, one level deep is enough for v1 (deeper nesting is a sign to use Graph).
- **Drag blocks** from a tray (searchable, by category) into a row; reorder by drag; drag a row to reorder rows; drag an object from the Hierarchy onto an entity slot to target it.
- Inline slot editing: click a pill to edit it in place (number scrubbing reuses `scrubbable_field.dart`).
- Rows can be disabled (greyed out, skipped in generation) and commented.

### Graph editor

- Infinite canvas, pan/zoom, minimap for large graphs, comment boxes and reroute dots.
- **Exec wires** (white/amber) carry "what runs next"; **data wires** (colored by type) carry values.
- Free-form: wires may merge and loop back. Flow nodes: Branch (if/else), Sequence, Repeat N, For each, While, Wait (→ `after`), Do once, Gate.
- **Local variables** on the graph (get/set nodes) and **functions**: collapse a selection into a reusable node within the same graph.
- Right-click the canvas (or drag off a pin) to search and add a node filtered to what fits that pin.
- Auto-arrange command for tidiness.

### Code generation

- Pure function: `logic data → Ember Script source`, deterministic (same input → byte-identical output), with stable ordering so diffs are small.
- Runs on every settled edit (same debounce the undo history uses), then recompiles through `EmberScripts`. Generation or compile errors are shown on the offending row/node and in the Problems list; the last good script keeps running.
- Events group into the matching callback (`onUpdate`, `onTriggerEnter(other)`…). Each row/event becomes a clearly commented block (`// Row 2: When touched by Player`).
- Graph flow: exec chains become statement sequences; Branch → `if/else`; loops → `for`/`while`; **Wait** splits the chain into an `after(seconds, () { ... })` callback; merges and loop-backs are emitted as small named local functions the chain calls. The generator must refuse (with a clear message on the node) shapes it can't express, rather than emitting wrong code.
- **Wait behaviour** *(Claude's call)*: by default a Wait **ignores re-triggers while it is waiting**, like Unreal's Delay. The generator adds a per-wait busy flag, so an every-frame row doesn't pile up timers. A slot on the block switches it to "Restart the wait" (cancel the pending timer and start again). This applies to Rows and Graph alike.
- **Waits inside loops** *(Claude's call)*: a loop whose body contains a Wait is generated as a self-calling function (`void _patrolStep(i) { ...; after(t, () => _patrolStep(i + 1)); }`), not as `for`/`while`. Loops without waits stay as plain `for`/`while`.
- Readability is a requirement: generated code should look like something a person would write, with comments naming the rows/nodes.

### Glow while playing

- When playing **in the editor**, the generator adds a trace call at the start of each row/node (`Logic.ran("<id>")`). The editor listens and briefly lights that row/node. Exported games are generated without trace calls.
- Glow is rate-limited per element so `onUpdate` rows pulse rather than strobe.

### Where it appears in the editor

- **Bottom drawer gets a "Logic" tab** under the game view. This is the "beside the game view" placement the user chose, after seeing a mockup of exactly this layout. Hierarchy and Inspector stay where they are.
- **Room for big graphs without hiding the game** *(Claude's call)*: when the Logic tab is active, the drawer can grow to about 70% of the editor's height, but the game view never shrinks below about 30% (minimum 180px). Double-click maximise is capped the same way while Logic is showing. Zen-mode-style focus (Tab) can still hide the side shelves for more width.
- Inside the tab: header with object name, logic name, style badge (Rows/Graph), and a **two-tab switch: [Rows or Graph] | Script** — the Script tab shows the generated code view-only with **Convert to code**.
- **Adding logic:** Inspector "Add → Logic" asks one question — *Rows (simple) or Graph (advanced)* — with a one-line description each, then names the file after the object.
- Selecting an object in the Hierarchy or viewport switches the Logic tab to its logic.

### Editing while the game plays *(Claude's call)*

The user picked this placement so they can press Play and watch the logic react while editing, so logic edits are allowed during Play.
- **Logic edits made during Play are kept** after Stop. They are project files, like scripts. The script hot-reloads (`EmberScripts.update` keeps running instances and their values). New `onStart` rows take effect on the next Play or restart, and the tab says so in a one-line hint.
- **Scene changes stay locked during Play,** as the engine works today: per-object Logic values, "add missing component" offers, Make unique, Add → Logic and Convert to code are disabled while playing, with a "Stop to change this" hint.
- **Logic has its own undo history,** project-level and per logic file, because `EditorHistory` is per scene, cleared on scene change, and records nothing during Play. Ctrl+Z goes to the logic history while focus is in the Logic tab.
- **Convert to code** isn't undoable through history, because it can touch objects in several scenes. It asks for confirmation first and keeps the original logic file in the project's recovery folder.

### Convert to code

Confirms, then: keeps the generated script as a normal editable `.ember` (renamed without the `.rows`/`.graph` part, trace calls removed), repoints every object using the logic to it, and deletes the logic file. Undoable.

### Doctor checks

Extend `lib/editor/doctor.dart`: logic referencing a missing tag, sound, animation clip or game value; blocks needing a component the object no longer has; logic files whose generated script is missing or stale.

## Build order

1. **Shared foundation:** file format + migration hook, block catalog (friendly + auto + custom code), game values, generator scaffolding, Logic tab shell, "Add → Logic", Script view + Convert to code, glow tracing.
2. **Rows editor** and Rows generation.
3. **Proof:** rebuild a simple template (Flappy Arcade) entirely with Rows and confirm it plays the same; ship one new beginner template built only with Rows.
4. **Graph editor** and Graph generation (flow nodes, waits, variables, functions).
5. **Proof:** build a behaviour with a wait and a loop (e.g. an enemy that patrols, pauses, and chases) as a Graph.

## Success

- Someone who has never coded rebuilds Flappy Arcade with Rows only and it plays the same.
- Generated scripts for that rebuild read like hand-written Ember Script.
- Every existing test still passes; new tests cover generation (golden files per block and per flow shape), file migration, Convert to code, and copy/"Make unique" behaviour.

## Left to the builder

- Exact JSON schema of `.rows` / `.graph` files (beyond being versioned).
- Widget structure, painting approach for the graph canvas (CustomPainter vs widgets), performance tactics for large graphs.
- Which friendly blocks ship first, beyond covering what the Flappy rebuild and the beginner template need.
- Visual styling details — keep to `EmberTheme` for now; the brand project will restyle later.
- Name of the trace API (`Logic.ran` is a placeholder) and how the editor receives it.
