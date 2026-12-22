/// Every block Logic rows (and later graphs) can use, defined once: a label
/// with typed slots and the Ember Script it turns into.
///
/// Labels, slot labels and choice labels are display only: `.rows` files
/// store block ids and slot values, and the code uses the raw values.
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

  /// What an enemy follows: `{'kind': 'nearest', 'tag': t}` (the nearest
  /// object tagged t), `{'kind': 'name', 'name': n}` or `{'kind': 'pointer'}`
  /// (the mouse or finger).
  target,

  /// One of [SlotDef.choices], written into the code as is.
  choice,
  expression,
  code,
}

class SlotDef {
  final String name;
  final SlotType type;
  final Object? defaultValue;

  /// What the slot is called in the tray and in problem messages (display
  /// only; [name] is what `.rows` files store).
  final String? label;

  /// For [SlotType.choice] and [SlotType.who]: each allowed value (as stored
  /// and written into the code) → the words shown for it.
  final Map<String, String> choiceLabels;

  /// For [SlotType.expression]: tapping it opens the Text editor (text with
  /// values) instead of the formula dialog.
  final bool textFirst;

  /// A word shown after the value: [unit] ("seconds"), or [unitOne]
  /// ("second") when the value is 1.
  final String? unit;
  final String? unitOne;

  /// For choice slots: what a problem message asks the user to pick
  /// ("how to compare" → "Pick how to compare: is, is not."). Default "one".
  final String? pick;

  const SlotDef(
    this.name,
    this.type, {
    this.defaultValue,
    this.label,
    this.choiceLabels = const {},
    this.textFirst = false,
    this.unit,
    this.unitOne,
    this.pick,
  });

  /// For [SlotType.choice] and [SlotType.who]: the allowed values.
  List<String> get choices => choiceLabels.keys.toList();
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

  /// Other words tray search finds it by (old names, words from code).
  final List<String> searchWords;

  /// Auto blocks: the first sentence of the reference entry, shown in the
  /// tray before the signature.
  final String? doc;

  /// Uses the thing it touched (`other`), so it only works in "When it
  /// touches" rows.
  final bool needsOther;

  /// The code used instead of [code] when the block's `target` slot is the
  /// mouse or finger.
  final String? pointerCode;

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
    this.searchWords = const [],
    this.doc,
    this.needsOther = false,
    this.pointerCode,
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

const _ops = {
  '==': 'is',
  '!=': 'is not',
  '<': 'is less than',
  '<=': 'is at most',
  '>': 'is more than',
  '>=': 'is at least',
};
const _whoLabels = {'self': 'this', 'other': 'the thing it touched'};
const _who = SlotDef('who', SlotType.who, defaultValue: 'self', label: 'who', choiceLabels: _whoLabels);

/// The health blocks say "this object", as the Doctor does ("Hurt this object").
const _healthWhoLabels = {'self': 'this object', 'other': 'the thing it touched'};
const _healthWho = SlotDef('who', SlotType.who, defaultValue: 'self', label: 'who', choiceLabels: _healthWhoLabels);
const _healthWhoOther = SlotDef('who', SlotType.who, defaultValue: 'other', label: 'who', choiceLabels: _healthWhoLabels);

/// A value or number slot.
const _value = 'value';

/// The state blocks' slots. The editor fills both when the block is dropped.
const _stateValue = SlotDef('value', SlotType.stateValue, label: _value);
const _stateOption = SlotDef('state', SlotType.stateOption, label: 'state');

/// The off-screen blocks' side, and the code for each (cond.offScreen; the
/// generator writes "When it leaves the screen" itself).
const _side = SlotDef('side', SlotType.choice,
    defaultValue: 'any side',
    label: 'side',
    pick: 'a side',
    choiceLabels: {'any side': 'any side', 'left': 'left', 'right': 'right', 'top': 'top', 'bottom': 'bottom'});
const Map<String, String> _offScreenCode = {
  'any side': '!self.onScreen',
  'left': 'self.offScreen("left")',
  'right': 'self.offScreen("right")',
  'top': 'self.offScreen("top")',
  'bottom': 'self.offScreen("bottom")',
};

/// A speed: "1 pixel a second", "120 pixels a second".
const _speed = SlotDef('speed', SlotType.expression, defaultValue: 100, label: 'speed', unit: 'pixels a second', unitOne: 'pixel a second');
const _seconds = SlotDef('seconds', SlotType.number, defaultValue: 1, label: 'seconds', unit: 'seconds', unitOne: 'second');

/// What an enemy follows, looks at or measures to.
const _target = SlotDef('target', SlotType.target, defaultValue: {'kind': 'nearest', 'tag': 'player'}, label: 'who');

/// Chase and flee speed.
const _enemySpeed = SlotDef('speed', SlotType.expression, defaultValue: 80, label: 'speed', unit: 'pixels a second', unitOne: 'pixel a second');

/// The way a sprite's picture faces (the slimes face left).
const _artFaces = SlotDef('art', SlotType.choice,
    defaultValue: 'right', label: 'direction', pick: 'the way its picture faces', choiceLabels: {'right': 'right', 'left': 'left'});

/// "Bounce the thing it touched up" by default.
const _whoOther = SlotDef('who', SlotType.who, defaultValue: 'other', label: 'who', choiceLabels: _whoLabels);

/// The off-screen blocks: they need a Camera 2D in the scene.
const Set<String> offScreenBlocks = {'event.leaves', 'cond.offScreen'};

/// Blocks that do arithmetic on their 'target' value: it must be a number.
const Set<String> numberTargetBlocks = {'act.add', 'act.subtract', 'act.raiseTo', 'act.lowerTo', 'act.addPerSecond'};

const List<BlockDef> _friendly = [
  // --- Events
  BlockDef(
      id: 'event.start', kind: BlockKind.event, category: 'Events', icon: '⚡', label: 'When this appears', code: '', callback: 'onStart()',
      searchWords: ['start', 'game starts', 'begin', 'spawned', 'created']),
  BlockDef(
      id: 'event.frame', kind: BlockKind.event, category: 'Events', icon: '⚡', label: 'Always', code: '', callback: 'onUpdate(dt)',
      searchWords: ['every frame', 'update', 'forever', 'loop']),
  BlockDef(
      id: 'event.every', kind: BlockKind.event, category: 'Events', icon: '⏱', label: 'Every {seconds}', code: '',
      slots: [_seconds], callback: 'onUpdate(dt)', searchWords: ['timer', 'repeat', 'interval']),
  BlockDef(
      id: 'event.action', kind: BlockKind.event, category: 'Events', icon: '⚡', label: 'When the {action} button is pressed',
      code: 'Input.actionPressed({action})', slots: [SlotDef('action', SlotType.action, defaultValue: 'jump', label: 'button')], callback: 'onUpdate(dt)',
      searchWords: ['input', 'press', 'action']),
  BlockDef(
      id: 'event.key', kind: BlockKind.event, category: 'Events', icon: '⌨', label: 'When the {key} key is pressed',
      code: 'Input.pressed({key})', slots: [SlotDef('key', SlotType.key, defaultValue: 'Space', label: 'key')], callback: 'onUpdate(dt)',
      searchWords: ['keyboard', 'press']),
  BlockDef(
      id: 'event.click', kind: BlockKind.event, category: 'Events', icon: '👆', label: 'When anywhere on the screen is clicked or tapped',
      code: 'Input.click', callback: 'onUpdate(dt)', searchWords: ['tap', 'mouse', 'touch']),
  BlockDef(
      id: 'event.clicked', kind: BlockKind.event, category: 'Events', icon: '👆', label: 'When this is clicked or tapped',
      code: 'self.clicked', callback: 'onUpdate(dt)', twoDOnly: true,
      help: "Works with a mouse or a finger. For menu buttons, use 'When menu button … is clicked'.",
      searchWords: ['tap', 'mouse', 'touch']),
  // Written by the generator itself (rows_generator.dart): it remembers whether it was on screen.
  BlockDef(
      id: 'event.leaves', kind: BlockKind.event, category: 'Events', icon: '⇱', label: 'When it leaves the screen ({side})', code: '',
      slots: [_side], callback: 'onUpdate(dt)', twoDOnly: true,
      help: 'Needs a Camera 2D in the scene.\nRuns once, as it goes out of view, after it has been seen. To clean up objects that may never be seen, use "It is off the screen".',
      searchWords: ['off screen', 'exit', 'out of view']),
  BlockDef(
      id: 'event.actionOrTap', kind: BlockKind.event, category: 'Events', icon: '👆', label: 'When the {action} button is pressed or the screen is tapped',
      code: 'Input.actionPressed({action}) || Input.click', slots: [SlotDef('action', SlotType.action, defaultValue: 'jump', label: 'button')],
      callback: 'onUpdate(dt)', searchWords: ['input', 'click', 'flap']),
  BlockDef(
      id: 'event.touched', kind: BlockKind.event, category: 'Events', icon: '⚡', label: 'When it touches {who}', code: '{who}',
      slots: [SlotDef('who', SlotType.entityFilter, defaultValue: {'kind': 'tag', 'value': 'player'}, label: 'who')],
      callback: 'onTriggerEnter(other)', twoDOnly: true, searchWords: ['touched by', 'collide', 'collision', 'hit', 'trigger', 'overlap']),
  BlockDef(
      id: 'event.touching', kind: BlockKind.event, category: 'Events', icon: '⚡', label: 'While it touches {who} ({often})', code: '{who}',
      slots: [
        SlotDef('who', SlotType.entityFilter, defaultValue: {'kind': 'tag', 'value': 'player'}, label: 'who'),
        SlotDef('often', SlotType.choice, defaultValue: 'second', label: 'how often', pick: 'how often',
            choiceLabels: {'second': 'once a second', 'frame': 'every frame'}),
      ],
      callback: 'onUpdate(dt)', twoDOnly: true,
      help: 'Keeps running while the two overlap: lava, healing pools, conveyors. "The thing it touched" is each object touching it.',
      searchWords: ['overlap', 'inside', 'stay', 'standing', 'lava', 'keep touching']),
  BlockDef(
      id: 'event.reaches', kind: BlockKind.event, category: 'Events', icon: '⚡', label: 'When {value} reaches {target}',
      code: '{value} >= {target}',
      slots: [
        SlotDef('value', SlotType.valueRef, defaultValue: {'logic': 'score'}, label: _value),
        SlotDef('target', SlotType.expression, defaultValue: 10, label: _value),
      ],
      callback: 'onUpdate(dt)', searchWords: ['goal', 'target']),
  // Written by the generator itself (rows_generator.dart): it remembers the value between frames.
  BlockDef(
      id: 'event.stateBecomes', kind: BlockKind.event, category: 'Events', icon: '⇄', label: 'When {value} switches to {state}', code: '',
      slots: [_stateValue, _stateOption], callback: 'onUpdate(dt)',
      help: 'Runs once, on the frame the value becomes this state (and on the first frame if it already is).',
      searchWords: ['state', 'changes']),
  BlockDef(
      id: 'event.damaged', kind: BlockKind.event, category: 'Events', icon: '💥', label: 'When it gets hurt', code: '',
      callback: 'onDamaged(amount, source)', requires: ['HealthComponent'], searchWords: ['damage', 'hit']),
  BlockDef(
      id: 'event.dies', kind: BlockKind.event, category: 'Events', icon: '💀', label: 'When its health runs out', code: '',
      callback: 'onDeath(killer)', requires: ['HealthComponent'],
      help: 'An object whose Health has Remove On Death off stays in the game (Health added by blocks to a player has it off): '
          'choose what happens, like Restart the level. Otherwise it is removed.',
      searchWords: ['die', 'death', 'dead', 'killed']),
  // Runs after the Platformer Controller moved (rows_generator.dart), only with 'Run and jump' in the logic.
  BlockDef(
      id: 'event.jumps', kind: BlockKind.event, category: 'Events', icon: '⤒', label: 'When it jumps', code: '_ctlJumped',
      callback: 'onUpdate(dt)', requires: ['CharacterController2DComponent']),
  BlockDef(
      id: 'event.button', kind: BlockKind.event, category: 'Events', icon: '🔘', label: 'When menu button {name} is clicked',
      code: 'action == {name}', slots: [SlotDef('name', SlotType.text, defaultValue: 'start', label: 'button name')], callback: 'onUIAction(action)',
      searchWords: ['UI', 'button', 'menu', 'press']),

  // --- Conditions
  // Blocks that read a component check it is there first: a missing one (the
  // Doctor reports it) must not stop the rest of the frame, controls included.
  BlockDef(
      id: 'cond.compare', kind: BlockKind.condition, category: 'Conditions', icon: '?', label: '{a} {op} {b}', code: '{a} {op} {b}',
      slots: [
        SlotDef('a', SlotType.expression, defaultValue: {'logic': 'score'}, label: _value),
        SlotDef('op', SlotType.choice, defaultValue: '>=', label: 'is…', choiceLabels: _ops, pick: 'how to compare'),
        SlotDef('b', SlotType.expression, defaultValue: 10, label: _value),
      ],
      searchWords: ['if', 'compare', 'equals', 'greater', 'less', 'more']),
  BlockDef(
      id: 'cond.stateIs', kind: BlockKind.condition, category: 'Conditions', icon: '⇄', label: '{value} {is} {state}', code: '',
      variantSlot: 'is',
      variants: {'is': '{value} == {state}', 'is not': '{value} != {state}'},
      slots: [_stateValue, SlotDef('is', SlotType.choice, defaultValue: 'is', label: 'is…', choiceLabels: {'is': 'is', 'is not': 'is not'}, pick: 'how to compare'), _stateOption],
      trayText: '[value] is / is not [state]', searchWords: ['state', 'if']),
  BlockDef(
      id: 'cond.paused', kind: BlockKind.condition, category: 'Conditions', icon: '⏸', label: 'The game {is} paused', code: '',
      variantSlot: 'is',
      variants: {'is': 'Game.paused', 'is not': '!Game.paused'},
      slots: [SlotDef('is', SlotType.choice, defaultValue: 'is', label: 'is…', choiceLabels: {'is': 'is', 'is not': 'is not'}, pick: 'how to compare')],
      searchWords: ['paused', 'pause']),
  BlockDef(
      id: 'cond.offScreen', kind: BlockKind.condition, category: 'Conditions', icon: '⇱', label: 'It is off the screen ({side})', code: '',
      variantSlot: 'side', variants: _offScreenCode, slots: [_side], twoDOnly: true,
      help: 'Needs a Camera 2D in the scene.\nTrue every frame its whole box is out of view: good for removing objects that have gone. To act once as it goes, use "When it leaves the screen".',
      searchWords: ['off screen', 'visible', 'out of view']),
  BlockDef(
      id: 'cond.chance', kind: BlockKind.condition, category: 'Conditions', icon: '🎲', label: 'With a {percent}% chance',
      code: 'chance({percent} / 100)', slots: [SlotDef('percent', SlotType.number, defaultValue: 50, label: 'percent')],
      searchWords: ['random', 'probability', 'percent']),
  BlockDef(
      id: 'cond.tagged', kind: BlockKind.condition, category: 'Conditions', icon: '🏷', label: '{who} is tagged {tag}',
      code: '{who}.hasTag({tag})', slots: [_who, SlotDef('tag', SlotType.tag, defaultValue: 'player', label: 'tag')], searchWords: ['has tag', 'tag']),
  BlockDef(
      id: 'cond.grounded', kind: BlockKind.condition, category: 'Conditions', icon: '⏚', label: 'It is on the ground',
      code: '(self.has("controller") && self.controller.grounded)', requires: ['CharacterController2DComponent'], twoDOnly: true,
      searchWords: ['grounded', 'floor', 'standing']),
  BlockDef(
      id: 'cond.running', kind: BlockKind.condition, category: 'Conditions', icon: '🏃', label: 'It is running',
      code: '(self.has("controller") && self.controller.velocity.x.abs() > 20)', requires: ['CharacterController2DComponent'], searchWords: ['moving']),
  BlockDef(
      id: 'cond.inAir', kind: BlockKind.condition, category: 'Conditions', icon: '⤒', label: 'It is in the air',
      code: '(self.has("controller") && !self.controller.grounded)', requires: ['CharacterController2DComponent'], twoDOnly: true,
      searchWords: ['jumping', 'falling']),
  BlockDef(
      id: 'cond.walking', kind: BlockKind.condition, category: 'Conditions', icon: '🚶', label: 'It is walking',
      code: '(self.has("mover") && self.mover.moving)', requires: ['TopDownController2DComponent'], searchWords: ['moving']),
  // Nothing tagged (or named) that way: far away, so the row doesn't run.
  BlockDef(
      id: 'cond.near', kind: BlockKind.condition, category: 'Conditions', icon: '◎', label: '{target} is within {distance}',
      code: '({target}?.distanceTo(self) ?? 99999) <= {distance}',
      pointerCode: 'self.distanceTo({target}) <= {distance}',
      slots: [_target, SlotDef('distance', SlotType.expression, defaultValue: 150, label: 'distance', unit: 'pixels', unitOne: 'pixel')],
      twoDOnly: true,
      help: 'Measured between the middles of their hitboxes.',
      searchWords: ['near', 'close', 'distance', 'range', 'nearby', 'sees', 'enemy', 'AI']),
  BlockDef(
      id: 'cond.above', kind: BlockKind.condition, category: 'Conditions', icon: '⤓', label: 'The thing it touched is above this',
      code: 'other.isAbove(self)', needsOther: true, twoDOnly: true,
      help: 'For "When it touches" rows: true when the middle of the thing it touched is higher than the top of this, like a player landing on an enemy.',
      searchWords: ['jump on', 'stomp', 'from above', 'on top', 'landed', 'squash', 'enemy']),

  // --- Actions: values
  BlockDef(
      id: 'act.set', kind: BlockKind.action, category: 'Change values', icon: '=', label: 'Set {target} to {value}', code: '{target} = {value};',
      slots: [
        SlotDef('target', SlotType.valueRef, defaultValue: {'logic': 'score'}, label: _value),
        SlotDef('value', SlotType.expression, defaultValue: 0, label: _value),
      ],
      searchWords: ['assign', 'change', 'variable']),
  BlockDef(
      id: 'act.add', kind: BlockKind.action, category: 'Change values', icon: '+', label: 'Add {amount} to {target}', code: '{target} += {amount};',
      slots: [
        SlotDef('amount', SlotType.expression, defaultValue: 1, label: 'amount'),
        SlotDef('target', SlotType.valueRef, defaultValue: {'logic': 'score'}, label: _value),
      ],
      searchWords: ['increase', 'plus', 'increment']),
  BlockDef(
      id: 'act.subtract', kind: BlockKind.action, category: 'Change values', icon: '−', label: 'Take {amount} from {target}',
      code: '{target} -= {amount};',
      slots: [
        SlotDef('amount', SlotType.expression, defaultValue: 1, label: 'amount'),
        SlotDef('target', SlotType.valueRef, defaultValue: {'logic': 'score'}, label: _value),
      ],
      searchWords: ['decrease', 'minus', 'subtract']),
  BlockDef(
      id: 'act.raiseTo', kind: BlockKind.action, category: 'Change values', icon: '⤒', label: "Raise {target} to {value} if it's higher",
      code: '{target} = max({target}, {value});',
      slots: [
        SlotDef('target', SlotType.valueRef, defaultValue: {'game': 'best'}, label: _value),
        SlotDef('value', SlotType.expression, defaultValue: {'game': 'score'}, label: _value),
      ],
      help: 'Keeps the bigger of the two, like a best score.', searchWords: ['max', 'best', 'high score']),
  BlockDef(
      id: 'act.lowerTo', kind: BlockKind.action, category: 'Change values', icon: '⤓', label: "Lower {target} to {value} if it's lower",
      code: '{target} = min({target}, {value});',
      slots: [
        SlotDef('target', SlotType.valueRef, defaultValue: {'game': 'best'}, label: _value),
        SlotDef('value', SlotType.expression, defaultValue: {'game': 'score'}, label: _value),
      ],
      help: 'Keeps the smaller of the two, like a best time.', searchWords: ['min', 'best time']),
  BlockDef(
      id: 'act.addPerSecond', kind: BlockKind.action, category: 'Change values', icon: '+', label: 'Change {target} by {amount} per second',
      code: '{target} += {amount} * dt;',
      slots: [
        SlotDef('target', SlotType.valueRef, defaultValue: {'logic': 'score'}, label: _value),
        SlotDef('amount', SlotType.expression, defaultValue: 1, label: 'amount'),
      ],
      needsDt: true, searchWords: ['over time', 'timer']),
  // The old save blocks: a game value "Saved on this device" does this without blocks.
  BlockDef(
      id: 'act.save', kind: BlockKind.action, category: 'Change values', icon: '💾', label: 'Remember {value} on this device as {key}',
      code: 'saveValue({key}, {value});',
      slots: [
        SlotDef('value', SlotType.expression, defaultValue: {'logic': 'score'}, label: _value),
        SlotDef('key', SlotType.text, defaultValue: 'best', label: 'key name'),
      ],
      searchWords: ['save', 'store']),
  BlockDef(
      id: 'val.saved', kind: BlockKind.value, category: 'Change values', icon: '💾', label: 'Remembered {key} (or {fallback})',
      code: 'loadValue({key}, {fallback})',
      slots: [
        SlotDef('key', SlotType.text, defaultValue: 'best', label: 'key name'),
        SlotDef('fallback', SlotType.expression, defaultValue: 0, label: _value),
      ],
      searchWords: ['load', 'saved']),

  // --- Health: every block checks the object has Health, so one without
  // it is simply not hurt. Hurting "other" counts this object as the source:
  // objects on the same team never hurt each other.
  BlockDef(
      id: 'act.damage', kind: BlockKind.action, category: 'Health', icon: '💥', label: 'Hurt {who} by {amount}',
      code: 'if ({who}.has("Health")) {who}.health.damage({amount});',
      slots: [_healthWhoOther, SlotDef('amount', SlotType.expression, defaultValue: 1, label: 'amount')],
      help: 'Not while it is invulnerable (just hurt), and never an object on the same team (Health → Team).',
      searchWords: ['damage', 'attack', 'hit']),
  BlockDef(
      id: 'act.heal', kind: BlockKind.action, category: 'Health', icon: '❤', label: 'Heal {who} by {amount}',
      code: 'if ({who}.has("Health")) {who}.health.heal({amount});', slots: [_healthWho, SlotDef('amount', SlotType.expression, defaultValue: 1, label: 'amount')],
      searchWords: ['restore']),
  BlockDef(
      id: 'act.defeat', kind: BlockKind.action, category: 'Health', icon: '💀', label: 'Take all the health of {who}',
      code: 'if ({who}.has("Health")) {who}.health.kill();',
      slots: [_healthWhoOther],
      help: 'Even while it is invulnerable, and whatever its team.', searchWords: ['kill', 'die', 'defeat']),
  BlockDef(
      id: 'val.health', kind: BlockKind.value, category: 'Health', icon: '❤', label: 'Health of {who}', code: '{who}.hp', slots: [_healthWho],
      searchWords: ['hp']),
  BlockDef(
      id: 'val.maxHealth', kind: BlockKind.value, category: 'Health', icon: '❤', label: 'Most health of {who}', code: '{who}.maxHp', slots: [_healthWho],
      searchWords: ['max hp', 'maximum']),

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
      slots: [
        SlotDef('jump', SlotType.choice, defaultValue: 'Space, W or ↑', label: 'jump keys', pick: 'the jump keys', choiceLabels: {'Space': 'Space', 'Space, W or ↑': 'Space, W or ↑'}),
      ],
      requires: ['CharacterController2DComponent'], twoDOnly: true,
      help: "← → or A D to run. On phones: the on-screen joystick and Jump button.\nSpeed and jump height are set in the controller's Inspector card.",
      searchWords: ['player', 'controls', 'platformer']),
  BlockDef(
      id: 'act.topDownControls', kind: BlockKind.action, category: 'Movement', icon: '🚶', label: 'Walk with the arrow keys or WASD',
      code: '_ctlWalk = Input.move;', requires: ['TopDownController2DComponent'], twoDOnly: true,
      help: "Arrow keys or W A S D to walk. On phones: the on-screen joystick.\nSpeed is set in the controller's Inspector card.",
      searchWords: ['player', 'controls', 'top-down']),
  BlockDef(
      id: 'act.moveWithKeys', kind: BlockKind.action, category: 'Movement', icon: '✥',
      label: 'Move with the arrow keys at {speed} ({axes})',
      code: '',
      variantSlot: 'axes',
      variants: {
        'in any direction': 'self.x += Input.direction.x * {speed} * dt;\nself.y += Input.direction.y * {speed} * dt;',
        'left and right only': 'self.x += Input.direction.x * {speed} * dt;',
        'up and down only': 'self.y += Input.direction.y * {speed} * dt;',
      },
      slots: [
        SlotDef('speed', SlotType.expression, defaultValue: 200, label: 'speed', unit: 'pixels a second', unitOne: 'pixel a second'),
        SlotDef('axes', SlotType.choice, defaultValue: 'in any direction', label: 'directions', pick: 'the directions', choiceLabels: {
          'in any direction': 'in any direction',
          'left and right only': 'left and right only',
          'up and down only': 'up and down only',
        }),
      ],
      needsDt: true, twoDOnly: true,
      help: 'Arrow keys or W A S D, or the on-screen joystick on phones. It goes through walls: for walls, use a controller.',
      searchWords: ['keyboard', 'controls', 'player']),
  BlockDef(
      id: 'act.dirMove', kind: BlockKind.action, category: 'Movement', icon: '→', label: 'Keep moving {direction} at {speed}',
      code: '',
      variantSlot: 'direction',
      variants: {
        'left': 'self.x -= {speed} * dt;',
        'right': 'self.x += {speed} * dt;',
        'up': 'self.y -= {speed} * dt;',
        'down': 'self.y += {speed} * dt;',
      },
      slots: [
        SlotDef('direction', SlotType.choice, defaultValue: 'left', label: 'direction', pick: 'a direction', choiceLabels: {'left': 'left', 'right': 'right', 'up': 'up', 'down': 'down'}),
        _speed,
      ],
      needsDt: true, twoDOnly: true, searchWords: ['scroll', 'direction']),
  BlockDef(
      id: 'act.setPos', kind: BlockKind.action, category: 'Movement', icon: '⌖', label: 'Place it at x {x}, y {y}',
      code: 'self.x = {x}; self.y = {y};',
      slots: [SlotDef('x', SlotType.expression, defaultValue: 0, label: _value), SlotDef('y', SlotType.expression, defaultValue: 0, label: _value)],
      searchWords: ['set position', 'teleport', 'move to', 'position']),
  BlockDef(
      id: 'act.move', kind: BlockKind.action, category: 'Movement', icon: '↘', label: 'Move {x} across and {y} down each second',
      code: 'self.x += {x} * dt; self.y += {y} * dt;',
      slots: [SlotDef('x', SlotType.expression, defaultValue: 100, label: 'pixels'), SlotDef('y', SlotType.expression, defaultValue: 0, label: 'pixels')],
      needsDt: true, searchWords: ['velocity', 'speed']),
  BlockDef(
      id: 'act.faceRun', kind: BlockKind.action, category: 'Movement', icon: '⇆', label: "Face the way it's running (art faces {art})",
      code: '',
      variantSlot: 'art',
      variants: {
        'right': 'if (self.has("controller") && self.has("sprite") && self.controller.velocity.x.abs() > 1) self.sprite.flipX = self.controller.velocity.x < 0;',
        'left': 'if (self.has("controller") && self.has("sprite") && self.controller.velocity.x.abs() > 1) self.sprite.flipX = self.controller.velocity.x > 0;',
      },
      slots: [_artFaces],
      requires: ['CharacterController2DComponent', 'FlameSpriteComponent'],
      help: 'Pick the way its picture faces: the slimes face left.',
      searchWords: ['flip', 'turn', 'mirror']),

  // --- Actions: enemies (and followers). Each target is looked up once in a
  // temporary named after the block ('_t_b7'), so values can't clash with it.
  // 'Walk toward' and 'Walk back and forth' only give the Platformer
  // Controller its input, like 'Run and jump': the generator moves it once
  // per frame after all rows (rows_generator.dart).
  BlockDef(
      id: 'act.chase', kind: BlockKind.action, category: 'Movement', icon: '➶', label: 'Move toward {target} at {speed}',
      code: 'var _t_{#id} = {target};\nif (_t_{#id} != null) self.moveToward(_t_{#id}, {speed} * dt);',
      slots: [_target, _enemySpeed],
      needsDt: true, twoDOnly: true,
      help: "Flies straight at it, through walls and without gravity: for flyers, top-down games and shooters. Stops when it gets there.\n"
          "On a Platformer Controller, use 'Walk toward'.",
      searchWords: ['follow', 'chase', 'seek', 'hunt', 'home in', 'enemy', 'AI', 'fly']),
  BlockDef(
      id: 'act.flee', kind: BlockKind.action, category: 'Movement', icon: '➷', label: 'Move away from {target} at {speed}',
      code: 'var _t_{#id} = {target};\n'
          'if (_t_{#id} != null) {\n'
          '  var _away_{#id} = self.directionTo(_t_{#id}) * -1;\n'
          '  self.x += _away_{#id}.x * {speed} * dt;\n'
          '  self.y += _away_{#id}.y * {speed} * dt;\n'
          '}',
      slots: [_target, _enemySpeed],
      needsDt: true, twoDOnly: true,
      help: 'Runs straight away from it, through walls and without gravity.',
      searchWords: ['flee', 'run away', 'escape', 'avoid', 'scared', 'enemy', 'AI']),
  BlockDef(
      id: 'act.walkToward', kind: BlockKind.action, category: 'Movement', icon: '🚶', label: 'Walk toward {target}',
      code: 'var _t_{#id} = {target};\nif (_t_{#id} != null && abs(_t_{#id}.x - self.x) > 4) _ctlRun = sign(_t_{#id}.x - self.x);',
      slots: [_target],
      requires: ['CharacterController2DComponent'], twoDOnly: true,
      help: "Walks left or right toward it on the Platformer Controller, so it falls and stops at walls. Put it in an Always row.\n"
          "Speed is set in the controller's Inspector card.",
      searchWords: ['follow', 'chase', 'enemy', 'AI', 'platformer']),
  BlockDef(
      id: 'act.patrol', kind: BlockKind.action, category: 'Movement', icon: '↔', label: 'Walk back and forth, turning at walls and edges',
      code: '_ctlRun = _patrolDir;\n_patrolOn = true;',
      requires: ['CharacterController2DComponent'], twoDOnly: true,
      help: "Walks on the Platformer Controller, starting to the left. It turns around at walls, at ledges and in front of spikes.\n"
          "Put it in an Always row. Speed is set in the controller's Inspector card.",
      searchWords: ['patrol', 'pace', 'walker', 'turn around', 'ledge', 'enemy', 'AI', 'platformer']),
  BlockDef(
      id: 'act.faceToward', kind: BlockKind.action, category: 'Movement', icon: '👀', label: 'Face toward {target} (art faces {art})',
      code: '',
      variantSlot: 'art',
      variants: {
        'right': 'var _t_{#id} = {target};\nif (_t_{#id} != null && self.has("sprite")) self.sprite.flipX = _t_{#id}.x < self.x;',
        'left': 'var _t_{#id} = {target};\nif (_t_{#id} != null && self.has("sprite")) self.sprite.flipX = _t_{#id}.x > self.x;',
      },
      slots: [_target, _artFaces],
      requires: ['FlameSpriteComponent'], twoDOnly: true,
      help: 'Turns its picture left or right to look at it. Pick the way its picture faces.',
      searchWords: ['look at', 'flip', 'turn', 'watch', 'enemy', 'AI']),
  BlockDef(
      id: 'act.bounce', kind: BlockKind.action, category: 'Movement', icon: '⤊', label: 'Bounce {who} up',
      code: 'if ({who}.has("controller")) {who}.controller.bounce();',
      slots: [_whoOther],
      twoDOnly: true,
      help: "Throws it up as high as it jumps. Only something with a Platformer Controller bounces.",
      searchWords: ['jump on', 'stomp', 'spring', 'trampoline', 'launch', 'enemy']),

  // --- Actions: look and sound
  BlockDef(
      id: 'act.text', kind: BlockKind.action, category: 'Look and sound', icon: 'T', label: 'Show {text} in {entityName}',
      code: 'setText({entityName}, {text});',
      slots: [
        SlotDef('entityName', SlotType.entityName, defaultValue: 'ScoreText', label: 'text object'),
        SlotDef('text', SlotType.expression, defaultValue: {'text': 'Hello'}, label: 'text', textFirst: true),
      ],
      searchWords: ['set text', 'label', 'display', 'write']),
  BlockDef(
      id: 'act.sound', kind: BlockKind.action, category: 'Look and sound', icon: '♪', label: 'Play sound {sound} at volume {volume}',
      code: 'playSound({sound}, volume: {volume});',
      slots: [SlotDef('sound', SlotType.sound, defaultValue: 'coin', label: 'sound'), SlotDef('volume', SlotType.number, defaultValue: 1, label: 'volume')],
      searchWords: ['audio', 'sfx', 'noise']),
  BlockDef(
      id: 'act.anim', kind: BlockKind.action, category: 'Look and sound', icon: '▶', label: 'Play animation {clip}',
      code: 'if (self.has("animator")) self.animator.play({clip});', slots: [SlotDef('clip', SlotType.animationClip, defaultValue: 'idle', label: 'animation')],
      requires: ['SpriteAnimatorComponent'], searchWords: ['sprite', 'clip']),

  // --- Actions: objects and game flow
  BlockDef(
      id: 'act.spawn', kind: BlockKind.action, category: 'Objects', icon: '✚', label: 'Make a copy of {template} at x {x}, y {y}',
      code: 'spawn({template}, vec({x}, {y}));',
      slots: [
        SlotDef('template', SlotType.spawnTemplate, defaultValue: 'Bullet', label: 'object'),
        SlotDef('x', SlotType.expression, defaultValue: 0, label: _value),
        SlotDef('y', SlotType.expression, defaultValue: 0, label: _value),
      ],
      searchWords: ['spawn', 'create', 'clone', 'new object']),
  BlockDef(
      id: 'act.destroy', kind: BlockKind.action, category: 'Objects', icon: '✕', label: 'Remove {who}', code: 'destroy({who});', slots: [_who],
      searchWords: ['destroy', 'delete', 'kill']),
  BlockDef(
      id: 'act.setState', kind: BlockKind.action, category: 'Game flow', icon: '⇄', label: 'Switch {value} to {state}', code: '{value} = {state};',
      slots: [_stateValue, _stateOption], searchWords: ['state', 'change']),
  BlockDef(
      id: 'act.restart', kind: BlockKind.action, category: 'Game flow', icon: '↺', label: 'Restart the level', code: 'restart();',
      searchWords: ['restart game', 'reset', 'reload', 'retry']),
  BlockDef(
      id: 'act.pause', kind: BlockKind.action, category: 'Game flow', icon: '⏸', label: 'Pause the game', code: 'pauseGame();',
      help: 'While paused, only menu button rows run (a button\'s hotkey counts).',
      searchWords: ['freeze', 'stop time', 'menu']),
  BlockDef(
      id: 'act.resume', kind: BlockKind.action, category: 'Game flow', icon: '▶', label: 'Resume the game', code: 'resumeGame();',
      searchWords: ['unpause', 'continue']),
  BlockDef(
      id: 'act.togglePause', kind: BlockKind.action, category: 'Game flow', icon: '⏯', label: 'Pause or resume the game',
      code: 'if (Game.paused) resumeGame(); else pauseGame();',
      help: 'While paused, only menu button rows run (a button\'s hotkey counts).',
      searchWords: ['toggle', 'pause button']),
  BlockDef(
      id: 'act.show', kind: BlockKind.action, category: 'Objects', icon: '👁', label: 'Show {object}',
      code: 'var _o_{#id} = find({object});\nif (_o_{#id} != null) _o_{#id}.enabled = true;',
      slots: [SlotDef('object', SlotType.entityName, defaultValue: 'Panel', label: 'object')],
      searchWords: ['appear', 'visible', 'unhide', 'panel', 'menu', 'enable']),
  BlockDef(
      id: 'act.hide', kind: BlockKind.action, category: 'Objects', icon: '🙈', label: 'Hide {object}',
      code: 'var _o_{#id} = find({object});\nif (_o_{#id} != null) _o_{#id}.enabled = false;',
      slots: [SlotDef('object', SlotType.entityName, defaultValue: 'Panel', label: 'object')],
      help: 'Hiding an object also stops its own rows until something shows it again. To start hidden, untick Enabled in the Inspector.',
      searchWords: ['disappear', 'invisible', 'disable', 'panel']),
  BlockDef(
      id: 'act.level', kind: BlockKind.action, category: 'Game flow', icon: '🚪', label: 'Go to level {level}', code: 'loadLevel({level});',
      slots: [SlotDef('level', SlotType.text, defaultValue: 'Level 2', label: 'level')], searchWords: ['scene', 'load']),
  BlockDef(
      id: 'act.wait', kind: BlockKind.action, category: 'Game flow', icon: '⏳', label: 'Wait {seconds} ({mode})', code: '',
      slots: [
        _seconds,
        SlotDef('mode', SlotType.choice, defaultValue: 'ignore', label: 'repeats', pick: 'what a repeat does', choiceLabels: {'ignore': 'ignore repeats', 'restart': 'start over on repeat'}),
      ],
      searchWords: ['delay', 'timer', 'after', 'pause']),
  BlockDef(
      id: 'act.code', kind: BlockKind.action, category: 'Custom code', icon: '{}', label: 'Custom code {code}', code: '{code}',
      slots: [SlotDef('code', SlotType.code, defaultValue: 'print("hello");', label: 'code')],
      help: "Ember Script, run where the row is. return; skips the rest of this logic's frame, including controls.", searchWords: ['script']),

  // --- Values
  BlockDef(
      id: 'val.random', kind: BlockKind.value, category: 'Numbers and info', icon: '🎲', label: 'Random number from {a} to {b}',
      code: 'randomRange({a}, {b})',
      slots: [SlotDef('a', SlotType.expression, defaultValue: 0, label: _value), SlotDef('b', SlotType.expression, defaultValue: 10, label: _value)],
      searchWords: ['dice', 'chance']),
  BlockDef(
      id: 'val.selfX', kind: BlockKind.value, category: 'Numbers and info', icon: 'x', label: 'My x position', code: 'self.x', searchWords: ['position']),
  BlockDef(
      id: 'val.selfY', kind: BlockKind.value, category: 'Numbers and info', icon: 'y', label: 'My y position', code: 'self.y', searchWords: ['position']),
  BlockDef(
      id: 'val.count', kind: BlockKind.value, category: 'Numbers and info', icon: '#', label: 'Number of {tag} objects',
      code: 'findAll({tag}).length', slots: [SlotDef('tag', SlotType.tag, defaultValue: 'coin', label: 'tag')], searchWords: ['how many', 'count']),
];

/// The tray category of blocks made from the Ember Script reference.
const String autoCategory = 'Everything else (code)';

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
            id: 'auto.${e.name}', kind: BlockKind.value, category: autoCategory, icon: '·', label: e.signature, code: e.name, auto: true, doc: firstSentence(e.doc)));
        continue;
      }
      final slots = <SlotDef>[];
      final args = <String>[];
      for (final p in _params(e.signature)) {
        if (p.contains(':') || p.contains('...')) continue; // named / optional extras keep their defaults
        if (p.contains('(') || p.contains('{')) {
          slots.add(const SlotDef('code', SlotType.code, defaultValue: '() {}', label: 'code'));
          args.add('{code}');
          continue;
        }
        final name = RegExp(r'[A-Za-z_]\w*').firstMatch(p)?.group(0) ?? 'value';
        var unique = name;
        for (var i = 2; slots.any((s) => s.name == unique); i++) {
          unique = '$name$i';
        }
        slots.add(SlotDef(unique, SlotType.expression, defaultValue: 0, label: unique));
        args.add('{$unique}');
      }
      out.add(BlockDef(
        id: 'auto.${e.name}',
        kind: BlockKind.action,
        category: autoCategory,
        icon: '·',
        label: '${e.name}(${[for (final s in slots) '{${s.name}}'].join(', ')})',
        code: '${e.name}(${args.join(', ')});',
        slots: slots,
        auto: true,
        doc: firstSentence(e.doc),
      ));
    }
    return out;
  }

  /// The first sentence of [doc], on one line, ending with a full stop.
  static String firstSentence(String doc) {
    final one = doc.replaceAll(RegExp(r'\s+'), ' ').trim();
    // A sentence ends before a capital, a quote, or a code word like "destroy() …".
    final end = RegExp(r'(?<!\b(e\.g|i\.e|etc))[.!?](?=\s+(?:[A-Z("]|[a-z_]\w*\()|$)').firstMatch(one);
    final s = end == null ? one : one.substring(0, end.start + 1);
    return s.isEmpty || RegExp(r'[.!?…:]$').hasMatch(s) ? s : '$s.';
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
