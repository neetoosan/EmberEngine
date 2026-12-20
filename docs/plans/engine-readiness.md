# Plan: engine readiness (complete 2D, then 3D import)

Two goals:

- **Part A, complete 2D readiness:** any common type of 2D game can be built
  in Ember without writing engine code.
- **Part B, 3D model import:** any model that imports cleanly into Godot also
  imports into Ember (glTF first).

This plan details roadmap Phase 4 ([sellable-roadmap.md](sellable-roadmap.md)).
Items marked (4.x) are the same work as that roadmap row.

## What "ready" means: the 2D genre checklist

A genre counts as ready when a small sample game or automated test plays
through it. New samples use a modern look: smooth painted art (gradients,
soft glow, no pixel art), glow sprites and particles, synth music. Their art
comes from `flutter test tool/painted/paint_art_test.dart`. Today:

| Genre | Status | Missing |
|---|---|---|
| Platformer | ✅ Ember Quest, 2D Platformer | none |
| Top-down action RPG | ✅ Ember Legends | none |
| Physics puzzle | ✅ Ember Siege | none |
| Arcade / one-button | ✅ Flappy Arcade | none |
| Match-3 / grid puzzle | ✅ Ember Gems | none |
| Card / board game | ✅ Ember Solitaire (`pick`, `layer`, drag in script) | a board-game sample (turns, AI opponent) |
| Visual novel / story | ✅ The Last Ember (Story Player) | localization, more text effects (colour, shake, speed) |
| Shoot-'em-up / bullet hell | ✅ Ember Nova (Bullet Pool 2D) | batching for ordinary sprites (bullets and glow particles are batched) |
| Metroidvania / large maps | ✅ Ember Spire (Camera Room 2D, UI Minimap, double jump / dash / wall jump) | chunked maps far bigger than 100 × 100 tiles (A2.3) |
| Tower defense | ✅ Ember Bastion (Path Follower 2D, grid building, homing/splash shots) | none |
| Roguelike | ✅ Ember Depths (seeded dungeons, auto-tiling, Light 2D) | light-blocking walls (shadows) |
| Strategy / city builder | ✅ Ember Isles (isometric TileMap, hex too, Y-sort, box selection, grid paths) | fog of war, an AI opponent that builds |
| Fighting game | ✅ Ember Clash (frame data at 60 steps/s, motion inputs, gamepads) | online play, rollback |
| Rhythm game | ✅ Ember Pulse (Music.time clock, charts, offset calibration) | beat-detection for players' own songs |
| Local co-op | ✅ Ember Kindred (1-4 players, drop-in, shared camera that zooms to fit, keyboard halves and pads) | split screen |
| Online multiplayer | ❌ | networking (needs a server decision) |

3D samples so far (Part B below covers model import):

| Genre (3D) | Status | Missing |
|---|---|---|
| First-person shooter | ✅ Ember Arena (primitives) | imported models, textures |
| Endless racer | ✅ Ember Rush (Blender cars and city as .glb, endless street, traffic, near misses, nitro, chase camera) | textures, engine sound, road shapes (curves, junctions) |

## Part A: complete 2D readiness

### A1. Input and workflow (biggest everyday friction first)

| # | Work | Done when |
|---|---|---|
| A1.1 | **Gamepad** (4.4) ✅: Xbox/PlayStation/generic pads (the `gamepads` package) on Windows, Android, web, macOS and Linux; pad 1 drives `Input.move` / `Input.action`; `Input.player(n)` (keyboard half + pad) and `Input.pad(n)`; motion inputs. Still to do: remapping in a settings screen, rumble. | Templates that use `Input.move` / `Input.action` play on a pad; 2-player tests pass. |
| A1.5 | **Phones and tablets** ✅: per-project orientation (landscape / portrait / auto, locked in Android and web exports, full screen) and per-game touch controls (none, joystick, up to 4 buttons that hold keys or actions; edited with a preview in Project Settings; every template has its own layout). | A template exported to Android opens in landscape with only the controls it uses. |
| A1.2 | **Drag-and-drop import + sprite-sheet slicer** (4.2): drop PNG/WAV/OGG/MP3 onto the editor; slice by grid or auto-detect. | Import a sheet and use its frames in under a minute. |
| A1.3 | **Animation editor** (4.3): pick frames, set FPS and loop, preview; writes Sprite Animator clips. | Clips made without editing JSON. |
| A1.4 | **Prefabs as files** (4.1): `.prefab` assets, edit once and every copy updates; `spawn("Crate")` loads them. | Templates use prefab files instead of hidden entities. |

### A2. World building

| # | Work |
|---|---|
| A2.1 | **Auto-tiling** (rules for edges and corners) and **several tilesets per map** (4.7). 16-piece wall auto-tiling ✅ (`tilemap.autotile`); corner (47-piece) rules and several tilesets per map still to do. |
| A2.2 | **Isometric and hex tilemaps** ✅ (Layout on the TileMap, back-to-front drawing, picking, paths) and **Y-sort** ✅ on Transform 2D. |
| A2.3 | **Tile layers** (background, decoration, collision, foreground) and **big maps in chunks** so only what is on screen is drawn and collided. |
| A2.4 | **Rooms and map:** ✅ Camera Room 2D (the camera keeps to the room and glides between rooms, `onRoomEnter`) and a UI Minimap that reveals what was explored (saved as text). A full-screen world map is still to do. |
| A2.5 | **Procedural helpers:** ✅ seeded random (`Random(seed)`), noise, room-and-corridor and cave generators that write into a tilemap, floor variation. |

### A3. Look and feel

| # | Work |
|---|---|
| A3.1 | **2D lights and shadows:** ✅ point lights (Light 2D with flicker) and ambient darkness on the Camera 2D, with glowing things drawn above it. Still to do: spot lights, light-blocking tiles (shadows), normal maps. |
| A3.2 | **Sprite shaders:** flash, outline, dissolve, palette swap, wave/distortion, written as Flutter fragment shaders. Those work on Windows, Android and web; checked on all three. |
| A3.3 | **Screen effects and transitions:** fades and wipes between levels, screen flash ✅, slow motion ✅ (`Game.timeScale`), a vignette ✅, chromatic aberration. Also done: additive glow sprites and particles, auto-scrolling parallax, glowing UI text and outline buttons. |
| A3.4 | **Tweens from Ember Script:** `tween(self, "x", 200, 0.5, "easeOut")` for UI and juice (the engine already has tweens; expose them). |

### A4. Animation

| # | Work |
|---|---|
| A4.1 | **Skeletal 2D animation:** bones, sprites attached to bones, keyframed clips, simple 2-bone IK; an editor timeline. |
| A4.2 | **Import an open skeletal format** (DragonBones JSON; Spine needs its own licence, so only if a user brings a Spine licence). |

### A5. Content, UI and text

| # | Work |
|---|---|
| A5.1 | **Localization** (4.6): string tables, `tr("key")`, a language picker, right-to-left text. |
| A5.2 | **More UI:** text input fields, scroll lists, grids (inventories, card hands), layout containers, sliders and toggles (settings menus), drag-and-drop between slots. |
| A5.3 | **Story tools:** ✅ done in the Story Player (portraits with expressions, choices with conditions, typewriter and `*stress*`, history, Auto/Skip, save slots). Still to do: localization and more text effects (colour, shake, speed). |
| A5.4 | **Audio:** mixer and music crossfade (4.5), looping music sections. Rhythm timing ✅ (`Music.time` follows the played position, pause, offset, end of song). |
| A5.5 | **Video playback** for intros and cutscenes (check package support on Windows, Android and web first). |

### A6. Scale and performance

| # | Work | Done when |
|---|---|---|
| A6.1 | **Sprite batching** (one `drawAtlas` per sheet) and **object pooling** for spawned bullets and particles. Bullets ✅ (Bullet Pool 2D: 2,000 bullets update in well under 4 ms) and glow particles ✅ are batched; ordinary sprites are not yet. | 2,000 moving sprites at 60 fps on a mid laptop and a mid Android phone. |
| A6.2 | **Spatial hashing** for hitboxes and triggers. | 500 enemies colliding without slowdown. |
| A6.3 | **Stress tests in CI** for big tilemaps (500 x 500), many entities, long play sessions (memory). | Numbers tracked per release. |

### A7. Multiplayer (decide scope with the sales model)

| # | Work |
|---|---|
| A7.1 | **Local multiplayer** ✅ shared screen: up to 4 players (`Input.player(n)`, pads 1-4), a Camera 2D that follows several targets and zooms to fit (`fitTargets`, `minZoom` / `maxZoom`, `keepInView`); Ember Kindred uses all of it, Ember Clash the 2-player input. Still to do: split screen (several cameras and viewports). |
| A7.2 | **Online, small scale:** host/join over WebSocket with a relay, entity sync and player input; online leaderboards. Needs a server, so it ties into the sales-model decision. |

### Order for Part A

A1 (input and workflow), then A6.1 (performance, so bigger games stay
smooth), then A2, A5, A3, A4, A7. Each finished item turns one or more ⚠️/❌
rows of the genre checklist green, preferably with a small sample template.

## Part B: 3D model import (Godot-style, glTF first)

Built in pure Dart so imports and imported games work on Windows, web and
Android. glTF 2.0 (`.gltf` / `.glb`) at the core like Godot, plus a few Unity
ideas: LOD naming, material remap by name, import presets.

### B1. glTF meshes and hierarchy (the core)

| # | Work | Done when |
|---|---|---|
| B1.1 | **glTF/.glb reader** in Dart ✅ (`lib/subsystems/three_d/gltf.dart`): JSON and binary chunks, buffers (GLB, data URIs, files next to a `.gltf`), accessors of every component type, triangle lists, strips and fans, normals (or flat ones), and nodes with TRS or a matrix. Vertex colours are not used yet. Tested on Blender 5.2 exports and a hand-written `.gltf`; Khronos, Kenney and Quaternius samples still to try. | Reads glTF sample models from Khronos, Kenney, Quaternius and Blender exports without errors. |
| B1.2 | **Materials** ✅: base colour (linear to sRGB), metallic/roughness, emissive with `KHR_materials_emissive_strength`, and alpha, mapped to `Material3D` (colour, glow, opacity). | A Blender material's colour and glow look the same in Ember. |
| B1.3 | **Model assets that save and export** ✅: the **Model 3D** component saves only the file path (and optionally one object); its parts are rebuilt on load and for `spawn` copies. Exported games carry the files and load them before the first scene. | Export a game with a model, run it on Windows and web. (Web ✅ with Ember Rush; Windows waits for the Visual Studio repair.) |
| B1.4 | **Import as a prefab:** a model becomes an entity tree, one child per Blender object, keeping the names ✅. It can be placed in scenes (Add Component → Model 3D) and spawned with `spawn(...)` ✅. Dragging a `.glb` into the editor is still to do. | Drag a `.glb` into the editor; it appears and can be moved, scaled and saved. |
| B1.5 | **Sidecar `model.glb.import`** (Godot's idea): scale, axis fix, which parts to import. Automatic re-import when the file changes on disk. | Re-exporting from Blender updates every scene that uses the model. |
| B1.6 | **Name hints** (Godot, plus Ember extras): `-noimp` ✅, `-ground` ✅ (drawn as ground), custom property `depthBias` ✅. Still to do: `-col`, `-colonly`, `-convcolonly` (box), `-rigid`, `-trigger`, `-emit` (glow), `_LOD0`/`_LOD1` (Unity). | A Blender object named `Crate-col` arrives with a working collider. |
| B1.7 | **Budget and Doctor:** triangle count shown on import. The Doctor warns about models that are too heavy for the CPU renderer, or that use features it can't show yet (textures, skinning). | Clear warnings instead of silent slowdowns. |

### B2. Textures

| # | Work |
|---|---|
| B2.1 | **Renderer:** UV coordinates through the vertex loop. Draw textured triangles with Flutter's `drawVertices` plus an image shader (the GPU does the texture work), batched per material. |
| B2.2 | **glTF textures:** base colour and emissive maps, embedded or as separate files, with sampler wrap and filter settings. Normal and roughness maps are ignored at first. |
| B2.3 | **Texture budget:** downscale large images on import (an import setting) to keep web and Android memory low. |

### B3. Animation

| # | Work |
|---|---|
| B3.1 | **Animation Player 3D:** plays glTF animation clips on node position/rotation/scale (rigid parts: doors, turrets, robot arms). Covers loop, blend and speed, with `self.animation.play("walk")` from Ember Script. |
| B3.2 | **Skinned meshes:** skeletons and joints, with skinning in the vertex loop (CPU, like the rest of the renderer). |
| B3.3 | **Shared animations:** a bone map onto a standard humanoid (Godot's bone map / Unity's Humanoid), so one animation set, such as Mixamo, works on many characters. |
| B3.4 | **Blend shapes (morph targets)** for faces and squash and stretch. |

### B4. More formats and polish

| # | Work |
|---|---|
| B4.1 | **OBJ (+ MTL):** simple, very common for props. |
| B4.2 | **`.blend` and FBX via conversion** (desktop editor only): run Blender in the background to convert to glTF, the same thing Godot does. No native FBX reader (the format is closed). Running Blender headless from a script already works: `tool/blender/rush_models.py` builds and exports Ember Rush's models. |
| B4.3 | **Material remap by name** (Unity): name a material `Metal` in Blender and it uses the project's Metal material. |
| B4.4 | **Import presets** and a **post-import Ember Script hook** (`onImport(model)`) for automatic fixes. |
| B4.5 | **Runtime loading:** games can load `.glb` files while running (mods, user content). |

### Compatibility checks

A test corpus of free CC0 models: Khronos glTF samples, Kenney, Quaternius,
and exports from the user's Blender generator. Each part of B lists which of them
import exactly as they do in Godot. Known gaps, until the renderer grows, are
listed in the README:

- no depth buffer;
- triangle budget of a few thousand per view;
- no normal maps.

### Order and size for Part B

B1 is the most valuable on its own: untextured low-poly models from
Blender. That's also what the user's generator should output first. Then B2
(textures), then B3 (animation), then B4.

Rough sizes: B1 L, B2 M, B3 L, B4 M.
