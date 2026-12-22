/// Every block Logic rows (and later graphs) can use, defined once: a label
/// with typed slots and the Ember Script it turns into.
library;

import '../core/entity.dart';
import '../core/transform2d.dart';
import '../scripting/api.dart';
import '../scripting/script_library.dart';

enum BlockKind { event, condition, action, value, flow }

enum SlotType {
  number,
  text,
  flag,
  color,
  key,
  action,
  sound,
  animationClip,
  tag,
  entityFilter,
  entityName,
  spawnTemplate,
  gameValue,
  logicValue,

  /// A game value or a logic value: `{'game': name}` or `{'logic': name}`.
  valueRef,

  /// A State value, stored like [valueRef]. Any other value is a problem.
  stateValue,

  /// One of the states of the block's `value` slot (a plain string).
  stateOption,

  /// `self` or `other`.
  who,

  /// One of [SlotDef.choices], written into the code as is.
  choice,
  expression,
  code,
}

class SlotDef {
  final String name;
  final SlotType type;
  final Object? defaultValue;

  /// For [SlotType.choice]: the allowed values.
  final List<String> choices;

  /// For [SlotType.expression]: tapping it opens the Text editor (text with
  /// values) instead of the formula dialog.
  final bool textFirst;

  const SlotDef(this.name, this.type, [this.defaultValue, this.choices = const []]) : textFirst = false;

  /// An expression slot that is usually text, so it opens the Text editor.
  const SlotDef.textFirst(this.name, [this.defaultValue])
      : type = SlotType.expression,
        choices = const [],
        textFirst = true;
}

class BlockDef {
  final String id;
  final BlockKind kind;
  final String category;
  final String icon;

  /// What the user reads, with `{slot}` placeholders.
  final String label;

  /// The Ember Script it becomes, with `{slot}` placeholders. For events: the
  /// guard condition ('' = always).
  final String code;
  final List<SlotDef> slots;

  /// Events only: the callback the row lives in, e.g. `onUpdate(dt)`.
  final String? callback;

  /// Component class names the object must have.
  final List<String> requires;
  final bool twoDOnly;

  /// Uses `dt`, so it only works in rows that run every frame.
  final bool needsDt;

  /// Made from an Ember Script reference entry (not hand-written).
  final bool auto;

  /// The code for each value of the [variantSlot] slot, used instead of
  /// [code]. Those values are readable text: they never appear in the code.
  final Map<String, String>? variants;
  final String? variantSlot;

  /// Shown when the pointer rests on the block in the tray.
  final String? help;

  /// The tray's text, when it isn't the label with `[slot]`s.
  final String? trayText;

  const BlockDef({
    required this.id,
    required this.kind,
    required this.category,
    required this.icon,
    required this.label,
    required this.code,
    this.slots = const [],
    this.callback,
    this.requires = const [],
    this.twoDOnly = false,
    this.needsDt = false,
    this.auto = false,
    this.variants,
    this.variantSlot,
    this.help,
    this.trayText,
  });

  SlotDef? slot(String name) {
    for (final s in slots) {
      if (s.name == name) return s;
    }
    return null;
  }

  /// Runs in a callback with `dt` (every frame / key / click rows).
  bool get isFrameEvent => kind == BlockKind.event && callback == 'onUpdate(dt)';
}

const _ops = ['==', '!=', '<', '<=', '>', '>='];
const _who = SlotDef('who', SlotType.who, 'self', ['self', 'other']);
const _whoOther = SlotDef('who', SlotType.who, 'other', ['self', 'other']);

/// The state blocks' slots. The editor fills both when the block is dropped.
const _stateValue = SlotDef('value', SlotType.stateValue);
const _stateOption = SlotDef('state', SlotType.stateOption);

/// The off-screen blocks' side, and the code for each (cond.offScreen; the
/// generator writes "When it leaves the screen" itself).
const _side = SlotDef('side', SlotType.choice, 'any side', ['any side', 'left', 'right', 'top', 'bottom']);
const Map<String, String> _offScreenCode = {
  'any side': '!self.onScreen',
  'left': 'self.offScreen("left")',
  'right': 'self.offScreen("right")',
  'top': 'self.offScreen("top")',
  'bottom': 'self.offScreen("bottom")',
};

/// The off-screen blocks: they need a Camera 2D in the scene.
const Set<String> offScreenBlocks = {'event.leaves', 'cond.offScreen'};

/// Blocks that do arithmetic on their 'target' value: it must be a number.
const Set<String> numberTargetBlocks = {'act.add', 'act.subtract', 'act.raiseTo', 'act.lowerTo', 'act.addPerSecond'};

const List<BlockDef> _friendly = [
  // --- Events
  BlockDef(id: 'event.start', kind: BlockKind.event, category: 'Events', icon: '⚡', label: 'When the game starts', code: '', callback: 'onStart()'),
  BlockDef(id: 'event.frame', kind: BlockKind.event, category: 'Events', icon: '⚡', label: 'Always', code: '', callback: 'onUpdate(dt)'),
  BlockDef(
      id: 'event.every', kind: BlockKind.event, category: 'Events', icon: '⏱', label: 'Every {seconds} seconds', code: '',
      slots: [SlotDef('seconds', SlotType.number, 1)], callback: 'onUpdate(dt)'),
  BlockDef(
      id: 'event.action', kind: BlockKind.event, category: 'Events', icon: '⚡', label: 'When {action} is pressed',
      code: 'Input.actionPressed({action})', slots: [SlotDef('action', SlotType.action, 'jump')], callback: 'onUpdate(dt)'),
  BlockDef(
      id: 'event.key', kind: BlockKind.event, category: 'Events', icon: '⌨', label: 'When key {key} is pressed',
      code: 'Input.pressed({key})', slots: [SlotDef('key', SlotType.key, 'Space')], callback: 'onUpdate(dt)'),
  BlockDef(
      id: 'event.click', kind: BlockKind.event, category: 'Events', icon: '👆', label: 'When anywhere on the screen is clicked or tapped',
      code: 'Input.click', callback: 'onUpdate(dt)'),
  BlockDef(
      id: 'event.clicked', kind: BlockKind.event, category: 'Events', icon: '👆', label: 'When this is clicked or tapped',
      code: 'self.clicked', callback: 'onUpdate(dt)', twoDOnly: true,
      help: "Works with a mouse or a finger. For menu buttons, use a UI Button and 'When UI button … is pressed'."),
  // Written by the generator itself (rows_generator.dart): it remembers whether it was on screen.
  BlockDef(
      id: 'event.leaves', kind: BlockKind.event, category: 'Events', icon: '⇱', label: 'When it leaves the screen ({side})', code: '',
      slots: [_side], callback: 'onUpdate(dt)', twoDOnly: true,
      help: 'Needs a Camera 2D in the scene.\nRuns once, as it goes out of view, after it has been seen. To clean up objects that may never be seen, use "It is off the screen".'),
  BlockDef(
      id: 'event.actionOrTap', kind: BlockKind.event, category: 'Events', icon: '👆', label: 'When {action} is pressed or the screen is tapped',
      code: 'Input.actionPressed({action}) || Input.click', slots: [SlotDef('action', SlotType.action, 'jump')], callback: 'onUpdate(dt)'),
  BlockDef(
      id: 'event.touched', kind: BlockKind.event, category: 'Events', icon: '⚡', label: 'When touched by {who}', code: '{who}',
      slots: [SlotDef('who', SlotType.entityFilter, {'kind': 'tag', 'value': 'player'})], callback: 'onTriggerEnter(other)', twoDOnly: true),
  BlockDef(
      id: 'event.reaches', kind: BlockKind.event, category: 'Events', icon: '⚡', label: 'When {value} reaches {target}',
      code: '{value} >= {target}',
      slots: [SlotDef('value', SlotType.valueRef, {'logic': 'score'}), SlotDef('target', SlotType.expression, 10)],
      callback: 'onUpdate(dt)'),
  // Written by the generator itself (rows_generator.dart): it remembers the value between frames.
  BlockDef(
      id: 'event.stateBecomes', kind: BlockKind.event, category: 'Events', icon: '⇄', label: 'When {value} switches to {state}', code: '',
      slots: [_stateValue, _stateOption], callback: 'onUpdate(dt)',
      help: 'Runs once, on the frame the value becomes this state (and on the first frame if it already is).'),
  BlockDef(
      id: 'event.damaged', kind: BlockKind.event, category: 'Events', icon: '💥', label: 'When it gets hurt', code: '',
      callback: 'onDamaged(amount, source)', requires: ['HealthComponent']),
  BlockDef(
      id: 'event.dies', kind: BlockKind.event, category: 'Events', icon: '💀', label: 'When its health runs out', code: '',
      callback: 'onDeath(killer)', requires: ['HealthComponent'],
      help: 'An object whose Health has Remove On Death off stays in the game (Health added by blocks to a player has it off): '
          'choose what happens, like Restart the game. Otherwise it is removed.'),
  // Runs after the Platformer Controller moved (rows_generator.dart), only with 'Run and jump' in the logic.
  BlockDef(
      id: 'event.jumps', kind: BlockKind.event, category: 'Events', icon: '⤒', label: 'When it jumps', code: '_ctlJumped',
      callback: 'onUpdate(dt)', requires: ['CharacterController2DComponent']),
  BlockDef(
      id: 'event.button', kind: BlockKind.event, category: 'Events', icon: '🔘', label: 'When UI button {name} is pressed',
      code: 'action == {name}', slots: [SlotDef('name', SlotType.text, 'start')], callback: 'onUIAction(action)'),

  // --- Conditions
  // Blocks that read a component check it is there first: a missing one (the
  // Doctor reports it) must not stop the rest of the frame, controls included.
  BlockDef(
      id: 'cond.compare', kind: BlockKind.condition, category: 'Conditions', icon: '?', label: '{a} {op} {b}', code: '{a} {op} {b}',
      slots: [SlotDef('a', SlotType.expression, {'logic': 'score'}), SlotDef('op', SlotType.choice, '>=', _ops), SlotDef('b', SlotType.expression, 10)]),
  BlockDef(
      id: 'cond.stateIs', kind: BlockKind.condition, category: 'Conditions', icon: '⇄', label: '{value} {is} {state}', code: '',
      variantSlot: 'is',
      variants: {'is': '{value} == {state}', 'is not': '{value} != {state}'},
      slots: [_stateValue, SlotDef('is', SlotType.choice, 'is', ['is', 'is not']), _stateOption],
      trayText: '[value] is / is not [state]'),
  BlockDef(
      id: 'cond.offScreen', kind: BlockKind.condition, category: 'Conditions', icon: '⇱', label: 'It is off the screen ({side})', code: '',
      variantSlot: 'side', variants: _offScreenCode, slots: [_side], twoDOnly: true,
      help: 'Needs a Camera 2D in the scene.\nTrue every frame its whole box is out of view: good for removing objects that have gone. To act once as it goes, use "When it leaves the screen".'),
  BlockDef(
      id: 'cond.chance', kind: BlockKind.condition, category: 'Conditions', icon: '🎲', label: '{percent}% chance',
      code: 'chance({percent} / 100)', slots: [SlotDef('percent', SlotType.number, 50)]),
  BlockDef(
      id: 'cond.tagged', kind: BlockKind.condition, category: 'Conditions', icon: '🏷', label: '{who} has tag {tag}',
      code: '{who}.hasTag({tag})', slots: [_who, SlotDef('tag', SlotType.tag, 'player')]),
  BlockDef(
      id: 'cond.grounded', kind: BlockKind.condition, category: 'Conditions', icon: '⏚', label: 'Is on the ground',
      code: '(self.has("controller") && self.controller.grounded)', requires: ['CharacterController2DComponent'], twoDOnly: true),
  BlockDef(
      id: 'cond.running', kind: BlockKind.condition, category: 'Conditions', icon: '🏃', label: 'It is running',
      code: '(self.has("controller") && self.controller.velocity.x.abs() > 20)', requires: ['CharacterController2DComponent']),
  BlockDef(
      id: 'cond.inAir', kind: BlockKind.condition, category: 'Conditions', icon: '⤒', label: 'It is in the air',
      code: '(self.has("controller") && !self.controller.grounded)', requires: ['CharacterController2DComponent'], twoDOnly: true),
  BlockDef(
      id: 'cond.walking', kind: BlockKind.condition, category: 'Conditions', icon: '🚶', label: 'It is walking',
      code: '(self.has("mover") && self.mover.moving)', requires: ['TopDownController2DComponent']),

  // --- Actions: values
  BlockDef(
      id: 'act.set', kind: BlockKind.action, category: 'Values', icon: '=', label: 'Set {target} to {value}', code: '{target} = {value};',
      slots: [SlotDef('target', SlotType.valueRef, {'logic': 'score'}), SlotDef('value', SlotType.expression, 0)]),
  BlockDef(
      id: 'act.add', kind: BlockKind.action, category: 'Values', icon: '+', label: 'Add {amount} to {target}', code: '{target} += {amount};',
      slots: [SlotDef('amount', SlotType.expression, 1), SlotDef('target', SlotType.valueRef, {'logic': 'score'})]),
  BlockDef(
      id: 'act.subtract', kind: BlockKind.action, category: 'Values', icon: '−', label: 'Take {amount} from {target}', code: '{target} -= {amount};',
      slots: [SlotDef('amount', SlotType.expression, 1), SlotDef('target', SlotType.valueRef, {'logic': 'score'})]),
  BlockDef(
      id: 'act.raiseTo', kind: BlockKind.action, category: 'Values', icon: '⤒', label: "Raise {target} to {value} if it's higher",
      code: '{target} = max({target}, {value});',
      slots: [SlotDef('target', SlotType.valueRef, {'game': 'best'}), SlotDef('value', SlotType.expression, {'game': 'score'})],
      help: 'Keeps the bigger of the two, like a best score.'),
  BlockDef(
      id: 'act.lowerTo', kind: BlockKind.action, category: 'Values', icon: '⤓', label: "Lower {target} to {value} if it's lower",
      code: '{target} = min({target}, {value});',
      slots: [SlotDef('target', SlotType.valueRef, {'game': 'best'}), SlotDef('value', SlotType.expression, {'game': 'score'})],
      help: 'Keeps the smaller of the two, like a best time.'),
  BlockDef(
      id: 'act.addPerSecond', kind: BlockKind.action, category: 'Values', icon: '+', label: 'Change {target} by {amount} per second',
      code: '{target} += {amount} * dt;',
      slots: [SlotDef('target', SlotType.valueRef, {'logic': 'score'}), SlotDef('amount', SlotType.expression, 1)], needsDt: true),
  // The old save blocks: a game value "Saved on this device" does this without blocks.
  BlockDef(
      id: 'act.save', kind: BlockKind.action, category: 'Values', icon: '💾', label: 'Remember {value} on this device as {key}',
      code: 'saveValue({key}, {value});',
      slots: [SlotDef('value', SlotType.expression, {'logic': 'score'}), SlotDef('key', SlotType.text, 'best')]),
  BlockDef(
      id: 'val.saved', kind: BlockKind.value, category: 'Values', icon: '💾', label: 'Remembered {key} (or {fallback})',
      code: 'loadValue({key}, {fallback})', slots: [SlotDef('key', SlotType.text, 'best'), SlotDef('fallback', SlotType.expression, 0)]),

  // --- Health: every block checks the object has Health, so one without
  // it is simply not hurt. Hurting "other" counts this object as the source:
  // objects on the same team never hurt each other.
  BlockDef(
      id: 'act.damage', kind: BlockKind.action, category: 'Health', icon: '💥', label: 'Hurt {who} by {amount}',
      code: 'if ({who}.has("Health")) {who}.health.damage({amount});',
      slots: [_whoOther, SlotDef('amount', SlotType.expression, 1)],
      help: 'Not while it is invulnerable (just hurt), and never an object on the same team (Health → Team).'),
  BlockDef(
      id: 'act.heal', kind: BlockKind.action, category: 'Health', icon: '❤', label: 'Heal {who} by {amount}',
      code: 'if ({who}.has("Health")) {who}.health.heal({amount});', slots: [_who, SlotDef('amount', SlotType.expression, 1)]),
  BlockDef(
      id: 'act.defeat', kind: BlockKind.action, category: 'Health', icon: '💀', label: "Take all of {who}'s health",
      code: 'if ({who}.has("Health")) {who}.health.kill();', slots: [_whoOther],
      help: 'Even while it is invulnerable, and whatever its team.'),
  BlockDef(id: 'val.health', kind: BlockKind.value, category: 'Health', icon: '❤', label: 'Health of {who}', code: '{who}.hp', slots: [_who]),
  BlockDef(id: 'val.maxHealth', kind: BlockKind.value, category: 'Health', icon: '❤', label: 'Most health of {who}', code: '{who}.maxHp', slots: [_who]),

  // --- Actions: movement
  // The two controls blocks only collect input in their row; the generator
  // moves the controller once per frame after all rows (rows_generator.dart).
  BlockDef(
      id: 'act.platformControls', kind: BlockKind.action, category: 'Movement', icon: '🏃', label: 'Run and jump with the keyboard (jump: {jump})',
      code: '',
      variantSlot: 'jump',
      variants: {
        'Space': '_ctlRun = Input.axis("horizontal");\n'
            '_ctlJumpHeld = Input.action("jump");\n'
            '_ctlJumpPressed = Input.actionPressed("jump");',
        'Space, W or ↑': '_ctlRun = Input.axis("horizontal");\n'
            '_ctlJumpHeld = Input.action("jump") || Input.action("up");\n'
            '_ctlJumpPressed = Input.actionPressed("jump") || Input.actionPressed("up");',
      },
      slots: [SlotDef('jump', SlotType.choice, 'Space, W or ↑', ['Space', 'Space, W or ↑'])],
      requires: ['CharacterController2DComponent'], twoDOnly: true,
      help: "← → or A D to run. On phones: the on-screen joystick and Jump button.\nSpeed and jump height are set in the controller's Inspector card."),
  BlockDef(
      id: 'act.topDownControls', kind: BlockKind.action, category: 'Movement', icon: '🚶', label: 'Walk with the arrow keys or WASD',
      code: '_ctlWalk = Input.move;', requires: ['TopDownController2DComponent'], twoDOnly: true,
      help: "Arrow keys or W A S D to walk. On phones: the on-screen joystick.\nSpeed is set in the controller's Inspector card."),
  BlockDef(
      id: 'act.moveWithKeys', kind: BlockKind.action, category: 'Movement', icon: '✥',
      label: 'Move with the arrow keys at {speed} pixels a second ({axes})',
      code: '',
      variantSlot: 'axes',
      variants: {
        'in any direction': 'self.x += Input.direction.x * {speed} * dt;\nself.y += Input.direction.y * {speed} * dt;',
        'left and right only': 'self.x += Input.direction.x * {speed} * dt;',
        'up and down only': 'self.y += Input.direction.y * {speed} * dt;',
      },
      slots: [
        SlotDef('speed', SlotType.expression, 200),
        SlotDef('axes', SlotType.choice, 'in any direction', ['in any direction', 'left and right only', 'up and down only']),
      ],
      needsDt: true, twoDOnly: true,
      help: 'Arrow keys or W A S D, or the on-screen joystick on phones. It goes through walls: for walls, use a controller.'),
  BlockDef(
      id: 'act.dirMove', kind: BlockKind.action, category: 'Movement', icon: '→', label: 'Keep moving {direction} at {speed} pixels a second',
      code: '',
      variantSlot: 'direction',
      variants: {
        'left': 'self.x -= {speed} * dt;',
        'right': 'self.x += {speed} * dt;',
        'up': 'self.y -= {speed} * dt;',
        'down': 'self.y += {speed} * dt;',
      },
      slots: [SlotDef('direction', SlotType.choice, 'left', ['left', 'right', 'up', 'down']), SlotDef('speed', SlotType.expression, 100)],
      needsDt: true, twoDOnly: true),
  BlockDef(
      id: 'act.setPos', kind: BlockKind.action, category: 'Movement', icon: '⌖', label: 'Set position to {x}, {y}',
      code: 'self.x = {x}; self.y = {y};', slots: [SlotDef('x', SlotType.expression, 0), SlotDef('y', SlotType.expression, 0)]),
  BlockDef(
      id: 'act.move', kind: BlockKind.action, category: 'Movement', icon: '↘', label: 'Move {x} across and {y} down each second',
      code: 'self.x += {x} * dt; self.y += {y} * dt;',
      slots: [SlotDef('x', SlotType.expression, 100), SlotDef('y', SlotType.expression, 0)], needsDt: true),
  BlockDef(
      id: 'act.faceRun', kind: BlockKind.action, category: 'Movement', icon: '⇆', label: "Face the way it's running",
      code: 'if (self.has("controller") && self.has("sprite") && self.controller.velocity.x.abs() > 1) self.sprite.flipX = self.controller.velocity.x < 0;',
      requires: ['CharacterController2DComponent', 'FlameSpriteComponent']),

  // --- Actions: look and sound
  BlockDef(
      id: 'act.text', kind: BlockKind.action, category: 'Look and sound', icon: 'T', label: 'Set text of {entityName} to {text}',
      code: 'setText({entityName}, {text});',
      slots: [SlotDef('entityName', SlotType.entityName, 'ScoreText'), SlotDef.textFirst('text', {'text': 'Hello'})]),
  BlockDef(
      id: 'act.sound', kind: BlockKind.action, category: 'Look and sound', icon: '♪', label: 'Play sound {sound} at volume {volume}',
      code: 'playSound({sound}, volume: {volume});',
      slots: [SlotDef('sound', SlotType.sound, 'coin'), SlotDef('volume', SlotType.number, 1)]),
  BlockDef(
      id: 'act.anim', kind: BlockKind.action, category: 'Look and sound', icon: '▶', label: 'Play animation {clip}',
      code: 'if (self.has("animator")) self.animator.play({clip});', slots: [SlotDef('clip', SlotType.animationClip, 'idle')], requires: ['SpriteAnimatorComponent']),

  // --- Actions: objects and game flow
  BlockDef(
      id: 'act.spawn', kind: BlockKind.action, category: 'Objects', icon: '✚', label: 'Spawn {template} at {x}, {y}',
      code: 'spawn({template}, vec({x}, {y}));',
      slots: [SlotDef('template', SlotType.spawnTemplate, 'Bullet'), SlotDef('x', SlotType.expression, 0), SlotDef('y', SlotType.expression, 0)]),
  BlockDef(id: 'act.destroy', kind: BlockKind.action, category: 'Objects', icon: '✕', label: 'Destroy {who}', code: 'destroy({who});', slots: [_who]),
  BlockDef(
      id: 'act.setState', kind: BlockKind.action, category: 'Game flow', icon: '⇄', label: 'Switch {value} to {state}', code: '{value} = {state};',
      slots: [_stateValue, _stateOption]),
  BlockDef(id: 'act.restart', kind: BlockKind.action, category: 'Game flow', icon: '↺', label: 'Restart the game', code: 'restart();'),
  BlockDef(
      id: 'act.level', kind: BlockKind.action, category: 'Game flow', icon: '🚪', label: 'Go to level {level}', code: 'loadLevel({level});',
      slots: [SlotDef('level', SlotType.text, 'Level 2')]),
  BlockDef(
      id: 'act.wait', kind: BlockKind.action, category: 'Game flow', icon: '⏳', label: 'Wait {seconds} seconds ({mode})', code: '',
      slots: [SlotDef('seconds', SlotType.number, 1), SlotDef('mode', SlotType.choice, 'ignore', ['ignore', 'restart'])]),
  BlockDef(
      id: 'act.code', kind: BlockKind.action, category: 'Custom code', icon: '{}', label: 'Custom code {code}', code: '{code}',
      slots: [SlotDef('code', SlotType.code, 'print("hello");')],
      help: "Ember Script, run where the row is. return; skips the rest of this logic's frame, including controls."),

  // --- Values
  BlockDef(
      id: 'val.random', kind: BlockKind.value, category: 'Numbers', icon: '🎲', label: 'Random number from {a} to {b}',
      code: 'randomRange({a}, {b})', slots: [SlotDef('a', SlotType.expression, 0), SlotDef('b', SlotType.expression, 10)]),
  BlockDef(id: 'val.selfX', kind: BlockKind.value, category: 'Numbers', icon: 'x', label: 'My x', code: 'self.x'),
  BlockDef(id: 'val.selfY', kind: BlockKind.value, category: 'Numbers', icon: 'y', label: 'My y', code: 'self.y'),
  BlockDef(
      id: 'val.count', kind: BlockKind.value, category: 'Numbers', icon: '#', label: 'Number of {tag} objects',
      code: 'findAll({tag}).length', slots: [SlotDef('tag', SlotType.tag, 'coin')]),
];

class BlockCatalog {
  static final BlockCatalog instance = BlockCatalog._();
  BlockCatalog._();

  List<BlockDef> get friendly => _friendly;

  List<BlockDef>? _auto;

  /// One block per global in the Ember Script reference, for full coverage.
  List<BlockDef> get auto => _auto ??= _buildAuto();

  final Map<String, BlockDef> _byId = {};

  BlockDef? byId(String id) {
    if (_byId.isEmpty) {
      for (final b in [..._friendly, ...auto]) {
        _byId[b.id] = b;
      }
    }
    return _byId[id];
  }

  /// The blocks that make sense on [e]: blocks whose required components are
  /// missing are left out, unless every missing one is in [addable] (the
  /// editor adds those when the block is dropped). 2D-only blocks stay in
  /// (the tray greys them out on objects that aren't 2D).
  List<BlockDef> forObject(EmberEntity e, {Set<String> addable = const {}}) {
    final have = {for (final c in e.components) c.runtimeType.toString()};
    return [
      for (final b in [..._friendly, ...auto])
        if (b.requires.every((r) => have.contains(r) || addable.contains(r))) b,
    ];
  }

  /// The components [def] needs that [e] doesn't have.
  static List<String> missingOn(BlockDef def, EmberEntity e) {
    final have = {for (final c in e.components) c.runtimeType.toString()};
    return [for (final r in def.requires) if (!have.contains(r)) r];
  }

  /// True if [e] is a 2D object (has a Transform 2D).
  static bool is2D(EmberEntity e) => e.hasComponent<Transform2DComponent>();

  static List<BlockDef> _buildAuto() {
    EmberScripts.instance; // makes sure the reference is registered
    final out = <BlockDef>[];
    for (final e in ScriptApi.globals) {
      if (e.name == 'logicRan') continue;
      if (!e.isMethod) {
        out.add(BlockDef(
            id: 'auto.${e.name}', kind: BlockKind.value, category: 'All of Ember Script', icon: '·', label: e.signature, code: e.name, auto: true));
        continue;
      }
      final slots = <SlotDef>[];
      final args = <String>[];
      for (final p in _params(e.signature)) {
        if (p.contains(':') || p.contains('...')) continue; // named / optional extras keep their defaults
        if (p.contains('(') || p.contains('{')) {
          slots.add(const SlotDef('code', SlotType.code, '() {}'));
          args.add('{code}');
          continue;
        }
        final name = RegExp(r'[A-Za-z_]\w*').firstMatch(p)?.group(0) ?? 'value';
        var unique = name;
        for (var i = 2; slots.any((s) => s.name == unique); i++) {
          unique = '$name$i';
        }
        slots.add(SlotDef(unique, SlotType.expression, 0));
        args.add('{$unique}');
      }
      out.add(BlockDef(
        id: 'auto.${e.name}',
        kind: BlockKind.action,
        category: 'All of Ember Script',
        icon: '·',
        label: '${e.name}(${[for (final s in slots) '{${s.name}}'].join(', ')})',
        code: '${e.name}(${args.join(', ')});',
        slots: slots,
        auto: true,
      ));
    }
    return out;
  }

  /// Splits `name(a, b, () { ... })` into its top-level parameters.
  static List<String> _params(String signature) {
    final open = signature.indexOf('(');
    final close = signature.lastIndexOf(')');
    if (open < 0 || close <= open) return const [];
    final inner = signature.substring(open + 1, close);
    final parts = <String>[];
    var depth = 0, start = 0;
    for (var i = 0; i < inner.length; i++) {
      final c = inner[i];
      if (c == '(' || c == '{' || c == '[') depth++;
      if (c == ')' || c == '}' || c == ']') depth--;
      if (c == ',' && depth == 0) {
        parts.add(inner.substring(start, i).trim());
        start = i + 1;
      }
    }
    final last = inner.substring(start).trim();
    if (last.isNotEmpty) parts.add(last);
    return parts;
  }
}
