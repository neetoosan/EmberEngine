/// Turns a `.rows` logic into Ember Script.
///
/// Pure and deterministic: the same rows always give byte-identical code. It
/// never throws: blocks it can't turn into code are reported as
/// [GenerationProblem]s and left out (a broken condition becomes `false`, so
/// its row doesn't run by accident).
library;

import 'dart:convert';

import '../scripting/game_values.dart';
import '../scripting/script_library.dart';
import 'block_catalog.dart';
import 'block_labels.dart';
import 'rows_model.dart';
import 'text_parts.dart';

class GenerationProblem {
  final String elementId;
  final String message;
  const GenerationProblem(this.elementId, this.message);

  @override
  String toString() => '$elementId: $message';
}

class GeneratedScript {
  final String source;

  /// 1-based line number → the row or block id it came from.
  final Map<int, String> lineToElement;
  final List<GenerationProblem> problems;
  const GeneratedScript(this.source, this.lineToElement, this.problems);
}

/// A slot value that can't be turned into code.
class SlotRenderError implements Exception {
  final String message;
  const SlotRenderError(this.message);
  @override
  String toString() => message;
}

/// Names the generator declares itself (player controls), so values can't use them.
const Set<String> rowsGeneratedNames = {'_ctlRun', '_ctlJumpHeld', '_ctlJumpPressed', '_ctlWalk', '_ctlJumped', '_patrolDir', '_patrolOn'};

/// For a block from a newer Ember (its id isn't in the catalog).
String newerBlockMessage(String blockId) => 'This block comes from a newer Ember ("$blockId"). Update Ember or remove it.';

/// "Pick a value." or 'Pick a value for "text object".'
String _pickFor(SlotDef slot) => slotLabel(slot) == 'value' ? 'Pick a value.' : 'Pick a value for "${slotLabel(slot)}".';

/// The choices of [slot] by their labels, for a problem message.
String _oneOf(SlotDef slot, Iterable<String> choices) => 'Pick ${slot.pick ?? 'one'}: ${[for (final c in choices) choiceLabel(slot, c)].join(', ')}.';

/// For a block that isn't the [kind] this place needs: from a newer Ember,
/// or a known block of another kind.
String _wrongBlock(String blockId, BlockCatalog catalog) =>
    catalog.byId(blockId) == null ? newerBlockMessage(blockId) : "This block can't go here.";

const _damagedText = 'This text is damaged. Type it again.';

const _otherOnly = '"The thing it touched" only works in rows that start with "When it touches".';

const _platformControls = 'act.platformControls';
const _topDownControls = 'act.topDownControls';
const _patrol = 'act.patrol';
const _walkToward = 'act.walkToward';

/// Blocks that give the Platformer Controller its input, and how a problem
/// message names them. Each works in Always rows only.
const _platformInput = {_platformControls: 'Run and jump', _patrol: 'Walk back and forth', _walkToward: 'Walk toward'};

/// Every controls block: one kind (platformer or top-down) per logic.
const _controlNames = {..._platformInput, _topDownControls: 'Walk with the arrow keys'};

/// After the Platformer Controller moved: "Walk back and forth" turns around
/// at a wall, a ledge or a hazard ahead (only on frames its row ran).
const _patrolTurn = [
  'if (_patrolOn && self.controller.blockedAhead(_patrolDir)) _patrolDir = -_patrolDir;',
  '_patrolOn = false;',
];

/// After the rows: the controller moves every frame, whether or not a row
/// gave it input, so gravity and slowing down keep working.
const _platformMove = [
  '// Platformer Controller: moves every frame so gravity keeps working',
  'self.controller.move(_ctlRun, _ctlJumpHeld, _ctlJumpPressed);',
  'var _ctlJumped = self.controller.jumped;',
  '_ctlRun = 0;',
  '_ctlJumpHeld = false;',
  '_ctlJumpPressed = false;',
];
const _topDownMove = [
  '// Top-Down Controller: moves every frame so it slows down smoothly',
  'self.mover.move(_ctlWalk);',
  '_ctlWalk = vec(0, 0);',
];

/// Callbacks in the order they appear in generated scripts.
const _callbackOrder = [
  'onStart()',
  'onUpdate(dt)',
  'onTriggerEnter(other)',
  'onTriggerExit(other)',
  'onDamaged(amount, source)',
  'onDeath(killer)',
  'onUIAction(action)',
];

/// An Ember Script string literal for [text].
String emberString(String text) => '"${_escapeBody(text)}"';

/// [text] escaped for the inside of an Ember Script string literal (no
/// quotes around it): every `$` is `\$`, so typed text never interpolates.
String _escapeBody(String text) {
  final b = StringBuffer();
  for (final r in text.runes) {
    final c = String.fromCharCode(r);
    b.write(switch (c) {
      '\\' => r'\\',
      '"' => r'\"',
      r'$' => r'\$',
      '\n' => r'\n',
      '\r' => r'\r',
      '\t' => r'\t',
      _ => c,
    });
  }
  return b.toString();
}

String _literal(Object v) => switch (v) {
      final String s => emberString(s),
      final bool b => '$b',
      final num n => '$n',
      _ => emberString('$v'),
    };

/// The code for one slot value. Throws [SlotRenderError] when it can't be
/// written: a missing game/logic value (when [gameValues]/[logicValues] are
/// given), a broken formula, `other` where there is no other object.
///
/// [gameValues] and [logicValues] map each value's name to its type; the
/// type decides how a value prints inside text (numbers are rounded).
String renderSlot(
  SlotDef slot,
  Object? value, {
  Map<String, GameValueType>? gameValues,
  Map<String, GameValueType>? logicValues,
  bool hasOther = true,
  BlockCatalog? catalog,
}) {
  final v = value ?? slot.defaultValue;
  String game(String name) {
    if (gameValues != null && !gameValues.containsKey(name)) throw SlotRenderError('There is no game value called "$name".');
    return 'Game.data[${emberString(name)}]';
  }

  String logic(String name) {
    // Written into the code as is, so only ever a plain word.
    if (!RegExp(r'^[A-Za-z_]\w*$').hasMatch(name)) throw SlotRenderError('"$name" is not a value name.');
    if (logicValues != null && !logicValues.containsKey(name)) throw SlotRenderError('This object has no value called "$name".');
    return name;
  }

  /// `"...${value}..."` for a text with values (`{'parts': …}`, see
  /// text_parts.dart). Values are always `${…}`, never `$name`.
  String textWith(Object? parts) {
    if (parts is! List) throw const SlotRenderError(_damagedText);
    final b = StringBuffer('"');
    for (final p in parts) {
      final part = textPartOf(p);
      switch (part) {
        case null:
          throw const SlotRenderError(_damagedText);
        case TextPiece(:final text):
          b.write(_escapeBody(text));
        case ValuePiece(:final name, :final isGame, :final digits):
          final code = isGame ? game(name) : logic(name);
          final type = (isGame ? gameValues : logicValues)?[name];
          // formatNumber shows a finite number rounded (or with digits) and
          // anything else (Infinity, a number value holding text) as it is.
          final shown = type == GameValueType.number ? 'formatNumber($code, $digits)' : code;
          b.write('\${$shown}');
      }
    }
    b.write('"');
    return b.toString();
  }

  String ref(Object? r) {
    if (r is Map && r['game'] is String) return game(r['game'] as String);
    if (r is Map && r['logic'] is String) return logic(r['logic'] as String);
    throw SlotRenderError(_pickFor(slot));
  }

  switch (slot.type) {
    case SlotType.number:
      if (v is num) return '$v';
      final n = num.tryParse('$v');
      if (n == null) throw SlotRenderError('"${slotLabel(slot)}" should be a number.');
      return '$n';
    case SlotType.flag:
      return '${v == true}';
    case SlotType.text:
    case SlotType.color:
    case SlotType.key:
    case SlotType.action:
    case SlotType.sound:
    case SlotType.animationClip:
    case SlotType.tag:
    case SlotType.entityName:
    case SlotType.spawnTemplate:
      return emberString('${v ?? ''}');
    case SlotType.gameValue:
      return game('$v');
    case SlotType.logicValue:
      return logic('$v');
    case SlotType.valueRef:
    case SlotType.stateValue:
      return ref(v);
    case SlotType.stateOption:
      // Checked against the value's states by the generator (generateRows).
      if (v is! String || v.isEmpty) throw const SlotRenderError('Pick a state.');
      return emberString(v);
    case SlotType.who:
      if (v == 'other') {
        if (!hasOther) throw const SlotRenderError(_otherOnly);
        return 'other';
      }
      return 'self';
    case SlotType.choice:
      if (!slot.choices.contains(v)) throw SlotRenderError(_oneOf(slot, slot.choices));
      return '$v';
    case SlotType.target:
      final t = v is Map ? v : const {};
      String named(Object? s) {
        if (s is! String || s.trim().isEmpty) throw const SlotRenderError('Pick what to follow.');
        return emberString(s);
      }
      return switch (t['kind']) {
        'nearest' => 'findNearest(${named(t['tag'])})',
        'name' => 'find(${named(t['name'])})',
        'pointer' => 'Input.mouse',
        _ => throw const SlotRenderError('Pick what to follow.'),
      };
    case SlotType.entityFilter:
      if (!hasOther) throw const SlotRenderError('This only works as the "When it touches" block.');
      final kind = v is Map ? v['kind'] : null, what = v is Map ? '${v['value'] ?? ''}' : '';
      return switch (kind) {
        'any' => 'true',
        'name' => 'other.name == ${emberString(what)}',
        _ => 'other.hasTag(${emberString(what)})',
      };
    case SlotType.code:
      final code = '${v ?? ''}';
      if (EmberScripts.check('code', 'void _f(dt, other) {\n$code\n}') != null) {
        throw const SlotRenderError('This custom code has a mistake.');
      }
      return code;
    case SlotType.expression:
      switch (v) {
        case final num n:
          return '$n';
        case final bool b:
          return '$b';
        case final String formula:
          return _operand(_formula(formula));
        case final Map m when m.containsKey('parts'):
          return textWith(m['parts']);
        case final Map m when m.containsKey('text'):
          return emberString('${m['text']}');
        case final Map m when m.containsKey('game') || m.containsKey('logic'):
          return ref(m);
        case final Map m when m['formula'] is String:
          return _operand(_formula(m['formula'] as String));
        case final Map m when m['block'] is Map:
          final BlockUse use;
          try {
            use = BlockUse.fromJson(m['block']);
          } on FormatException {
            throw const SlotRenderError('This value block is damaged. Pick it again.');
          }
          final def = (catalog ?? BlockCatalog.instance).byId(use.blockId);
          if (def == null || def.kind != BlockKind.value) throw SlotRenderError(_wrongBlock(use.blockId, catalog ?? BlockCatalog.instance));
          return _fill(def, use, (s, x) => renderSlot(s, x, gameValues: gameValues, logicValues: logicValues, hasOther: hasOther, catalog: catalog));
        default:
          throw SlotRenderError(slotLabel(slot) == 'value' ? 'This needs a value.' : '"${slotLabel(slot)}" needs a value.');
      }
  }
}

String _formula(String f) {
  if (f.trim().isEmpty || EmberScripts.check('formula', 'var _f = ($f);') != null) {
    throw SlotRenderError('The formula "$f" has a mistake.');
  }
  return f.trim();
}

/// A formula in parentheses, so it keeps its meaning next to the block's own
/// operators (`self.x -= (a + b) * dt`, `if ((n ?? 0) > 5)`). Numbers and
/// plain names (`-speed`, `self.x`) stay as they are.
String _operand(String formula) =>
    RegExp(r'^-?(\d+(\.\d+)?([eE][+-]?\d+)?|[A-Za-z_]\w*(\.[A-Za-z_]\w*)*)$').hasMatch(formula) ? formula : '($formula)';

/// [def]'s code with [use]'s slot values. `{#id}` is the block's id, for
/// temporaries of its own (`_t_b7`): block ids are plain words.
String _fill(BlockDef def, BlockUse use, String Function(SlotDef, Object?) render) {
  var code = def.code;
  final variants = def.variants;
  if (variants != null) {
    final slot = def.slot(def.variantSlot ?? '');
    final chosen = variants[slot == null ? null : (use.args[slot.name] ?? slot.defaultValue)];
    if (chosen == null) throw SlotRenderError(slot == null ? 'This block is damaged.' : _oneOf(slot, variants.keys));
    code = chosen;
  }
  final pointerCode = def.pointerCode, target = def.slot('target');
  if (pointerCode != null && target != null) {
    final t = use.args['target'] ?? target.defaultValue;
    if (t is Map && t['kind'] == 'pointer') code = pointerCode;
  }
  return code.replaceAll('{#id}', use.id).replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) {
    final slot = def.slot(m[1]!);
    if (slot == null) return m[0]!;
    return render(slot, use.args[slot.name]);
  });
}

/// The row label for a `//` comment: always one line, wherever a slot's
/// text holds newlines.
String _label(BlockDef def, BlockUse use, BlockCatalog catalog) =>
    blockSentence(def, use, comment: true, catalog: catalog).replaceAll(RegExp('[\r\n\u2028\u2029]'), ' ');

/// The blocks of [doc] that only work on 2D objects (for a logic on an
/// object that isn't 2D). Turned-off rows are left out.
List<GenerationProblem> twoDOnlyProblems(RowsDoc doc, {BlockCatalog? catalog}) {
  final cat = catalog ?? BlockCatalog.instance;
  return [
    for (final row in doc.rows)
      if (row.enabled)
        for (final use in row.blocks)
          if (cat.byId(use.blockId)?.twoDOnly ?? false) GenerationProblem(use.id, 'This block works on 2D objects only.'),
  ];
}

typedef _Line = (String text, String? element);

/// [gameValues] are the game values blocks may use, with their types
/// (default: the project's, from [GameValues]).
GeneratedScript generateRows(RowsDoc doc, {required String logicName, bool trace = false, BlockCatalog? catalog, Iterable<GameValue>? gameValues}) {
  final cat = catalog ?? BlockCatalog.instance;
  final gameList = [...(gameValues ?? GameValues.instance.all)];
  final games = {for (final v in gameList) v.name: v.type};
  final logicValues = {for (final v in doc.values) v.name: v.type};
  // The states of every State value, by 'game:name' / 'logic:name'.
  final stateLists = <String, List<String>>{
    for (final v in gameList)
      if (v.states != null) 'game:${v.name}': v.states!,
    for (final v in doc.values)
      if (v.states != null) 'logic:${v.name}': v.states!,
  };
  final problems = <GenerationProblem>[];
  final state = <String>[];
  final groups = <String, List<_Line>>{};

  /// "When it jumps" rows: they run after the controller moved.
  final jumpRows = <_Line>[];

  /// The controls this logic uses: the first controls block in an Always
  /// row ('Run and jump', 'Walk back and forth' and 'Walk toward' are the
  /// platformer kind). A logic has one kind; the other kind is a problem.
  /// Rows that are turned off count too: no input, but gravity keeps working.
  String? controls;
  var patrols = false;
  for (final row in doc.rows) {
    if (row.event.blockId != 'event.frame') continue;
    for (final a in [...row.actions, ...row.otherwise]) {
      if (_controlNames.containsKey(a.blockId)) controls ??= a.blockId;
      if (a.blockId == _patrol) patrols = true;
    }
  }
  final platform = _platformInput.containsKey(controls);
  bool sameKind(String id) => _platformInput.containsKey(id) == platform;

  /// State blocks: the value is a State value and each state is one of its
  /// states. Throws [SlotRenderError] otherwise.
  void checkStates(BlockDef def, BlockUse use) {
    final valueSlot = def.slots.where((s) => s.type == SlotType.stateValue).firstOrNull;
    if (valueSlot == null) return;
    final v = use.args[valueSlot.name] ?? valueSlot.defaultValue;
    renderSlot(valueSlot, v, gameValues: games, logicValues: logicValues); // a missing value is its own problem
    final name = v is Map ? (v['game'] ?? v['logic']) : null;
    final states = v is Map ? stateLists[v['game'] != null ? 'game:$name' : 'logic:$name'] : null;
    if (states == null) throw const SlotRenderError('Pick a State value.');
    for (final s in def.slots.where((s) => s.type == SlotType.stateOption)) {
      final state = use.args[s.name] ?? s.defaultValue;
      if (state is! String || state.isEmpty) throw const SlotRenderError('Pick a state.');
      if (!states.contains(state)) throw SlotRenderError('"$state" is not one of $name\'s states (${states.join(', ')}).');
    }
  }

  /// A compare (`==` / `!=`) or Set block on a State value with typed text:
  /// the text must be one of its states (a typo would never match).
  void checkStateTexts(BlockDef def, BlockUse use) {
    final List<(Object?, Object?)> pairs;
    if (def.id == 'cond.compare' && (use.args['op'] == '==' || use.args['op'] == '!=')) {
      pairs = [(use.args['a'], use.args['b']), (use.args['b'], use.args['a'])];
    } else if (def.id == 'act.set') {
      pairs = [(use.args['target'], use.args['value'])];
    } else {
      return;
    }
    for (final (ref, other) in pairs) {
      if (ref is! Map || other is! Map || other.length != 1 || other['text'] is! String) continue;
      final name = ref['game'] ?? ref['logic'];
      final states = stateLists[ref['game'] != null ? 'game:$name' : 'logic:$name'];
      final text = other['text'] as String;
      if (states != null && !states.contains(text)) {
        throw SlotRenderError('"$text" is not one of $name\'s states (${states.join(', ')}).');
      }
    }
  }

  /// Arithmetic blocks ([numberTargetBlocks]): the target is a number value.
  /// On a text, flag or state value the code would fail every frame.
  void checkNumberTarget(BlockDef def, BlockUse use) {
    if (!numberTargetBlocks.contains(def.id)) return;
    final slot = def.slot('target');
    if (slot == null) return;
    final v = use.args['target'] ?? slot.defaultValue;
    final type = v is Map ? (v['game'] is String ? games[v['game']] : logicValues[v['logic']]) : null;
    if (type != null && type != GameValueType.number) throw const SlotRenderError('Pick a number value.');
  }

  String render(BlockDef def, BlockUse use, {required bool hasOther}) {
    checkStates(def, use);
    checkStateTexts(def, use);
    checkNumberTarget(def, use);
    return _fill(def, use, (s, v) => renderSlot(s, v, gameValues: games, logicValues: logicValues, hasOther: hasOther, catalog: cat));
  }

  for (var index = 0; index < doc.rows.length; index++) {
    final row = doc.rows[index];
    if (!row.enabled) continue;
    final event = cat.byId(row.event.blockId);
    if (event == null || event.kind != BlockKind.event) {
      problems.add(GenerationProblem(row.event.id, _wrongBlock(row.event.blockId, cat)));
      continue;
    }
    if (event.id == 'event.jumps' && !platform) {
      problems.add(GenerationProblem(row.event.id, "Add 'Run and jump' to this logic first."));
      continue;
    }
    final callback = event.callback!;
    // "While it touches" runs every frame for each object touching it.
    final hasOther = callback.contains('other') || event.id == 'event.touching';
    final frame = event.isFrameEvent;

    String guard;
    try {
      guard = render(event, row.event, hasOther: hasOther);
    } on SlotRenderError catch (e) {
      problems.add(GenerationProblem(row.event.id, e.message));
      continue;
    }
    if (event.id == 'event.reaches') {
      // "Reaches" counts up or down to a number: a text (or a state) never does.
      final v = row.event.args['value'] ?? event.slot('value')!.defaultValue;
      final type = v is Map ? (v['game'] != null ? games[v['game']] : logicValues[v['logic']]) : null;
      if (type == GameValueType.text) {
        problems.add(GenerationProblem(row.event.id, "For states, use 'When … switches to'."));
        continue;
      }
    }

    final conditions = <String>[];
    for (final c in row.conditions) {
      final def = cat.byId(c.blockId);
      if (def == null || def.kind != BlockKind.condition) {
        problems.add(GenerationProblem(c.id, _wrongBlock(c.blockId, cat)));
        conditions.add('false');
        continue;
      }
      if (def.needsOther && !hasOther) {
        problems.add(GenerationProblem(c.id, _otherOnly));
        conditions.add('false');
        continue;
      }
      try {
        conditions.add(render(def, c, hasOther: hasOther));
      } on SlotRenderError catch (e) {
        problems.add(GenerationProblem(c.id, e.message));
        conditions.add('false');
      }
    }

    final lines = event.id == 'event.jumps' ? jumpRows : groups.putIfAbsent(callback, () => []);
    if (lines.isNotEmpty) lines.add(('', null));
    lines.add(('// Row ${index + 1}: ${_label(event, row.event, cat)}', row.id));

    void actions(List<BlockUse> list, int indent, {String? traceRow}) {
      final pad = '  ' * indent;
      if (trace && traceRow != null) lines.add(('${pad}logicRan(${emberString(traceRow)});', traceRow));
      for (var i = 0; i < list.length; i++) {
        final a = list[i];
        final def = cat.byId(a.blockId);
        if (def == null || def.kind != BlockKind.action) {
          problems.add(GenerationProblem(a.id, _wrongBlock(a.blockId, cat)));
          continue;
        }
        if (def.needsDt && !frame) {
          problems.add(GenerationProblem(a.id, 'Put this in an Always row, or a key or click row.'));
          continue;
        }
        if (def.needsOther && !hasOther) {
          problems.add(GenerationProblem(a.id, _otherOnly));
          continue;
        }
        if (_controlNames.containsKey(def.id)) {
          if (event.id != 'event.frame') {
            problems.add(GenerationProblem(a.id, 'Put this in an Always row.'));
            continue;
          }
          if (!sameKind(def.id)) {
            problems.add(GenerationProblem(a.id, "This logic already has '${_controlNames[controls]}'. A logic uses one kind of controls."));
            continue;
          }
        }
        if (def.id == 'act.wait') {
          String seconds, mode;
          try {
            seconds = renderSlot(def.slot('seconds')!, a.args['seconds']);
            mode = renderSlot(def.slot('mode')!, a.args['mode']);
          } on SlotRenderError catch (e) {
            problems.add(GenerationProblem(a.id, e.message));
            continue;
          }
          final flag = '_wait_${a.id}';
          final rest = list.sublist(i + 1);
          if (trace) lines.add(('${pad}logicRan(${emberString(a.id)});', a.id));
          if (mode == 'restart') {
            state.add('var $flag = 0;');
            lines.add(('$pad$flag += 1;', a.id));
            lines.add(('${pad}var _token_${a.id} = $flag;', a.id));
            lines.add(('${pad}after($seconds, () {', a.id));
            lines.add(('$pad  if ($flag != _token_${a.id}) return;', a.id));
            actions(rest, indent + 1);
            lines.add(('$pad});', a.id));
          } else {
            state.add('var $flag = false;');
            lines.add(('${pad}if (!$flag) {', a.id));
            lines.add(('$pad  $flag = true;', a.id));
            lines.add(('$pad  after($seconds, () {', a.id));
            lines.add(('$pad    $flag = false;', a.id));
            actions(rest, indent + 2);
            lines.add(('$pad  });', a.id));
            lines.add(('$pad}', a.id));
          }
          return;
        }
        String code;
        try {
          code = render(def, a, hasOther: hasOther);
        } on SlotRenderError catch (e) {
          problems.add(GenerationProblem(a.id, e.message));
          continue;
        }
        if (trace) lines.add(('${pad}logicRan(${emberString(a.id)});', a.id));
        for (final l in const LineSplitter().convert(code)) {
          lines.add(('$pad$l', a.id));
        }
      }
    }

    void body(int indent) {
      final pad = '  ' * indent;
      if (conditions.isEmpty) {
        actions(row.actions, indent, traceRow: row.id);
        return;
      }
      final joined = conditions.join(row.anyOf ? ' || ' : ' && ');
      lines.add(('${pad}if ($joined) {', row.id));
      actions(row.actions, indent + 1, traceRow: row.id);
      if (row.otherwise.isNotEmpty) {
        lines.add(('$pad} else {', row.id));
        actions(row.otherwise, indent + 1);
      }
      lines.add(('$pad}', row.id));
    }

    switch (event.id) {
      case 'event.touching':
        // Enter and exit keep a list of what touches it; every frame the row
        // runs for each of them (or once a second, starting right away).
        final list = '_touching_${row.id}', tick = '_tick_${row.id}';
        final String often;
        try {
          often = renderSlot(event.slot('often')!, row.event.args['often']);
        } on SlotRenderError catch (e) {
          problems.add(GenerationProblem(row.event.id, e.message));
          continue;
        }
        final perSecond = often != 'frame';
        final filter = guard.isEmpty ? 'true' : guard;
        state.add('var $list = [];');
        if (perSecond) state.add('var $tick = 0.0;');
        final label = _label(event, row.event, cat);
        final enter = groups.putIfAbsent('onTriggerEnter(other)', () => []);
        enter.insertAll(0, [
          ('// Row ${index + 1}: $label (starts)', row.id),
          ('if (($filter) && !$list.contains(other)) {', row.id),
          if (perSecond) ('  if ($list.isEmpty) $tick = 1;', row.id),
          ('  $list.add(other);', row.id),
          ('}', row.id),
          if (enter.isNotEmpty) ('', null),
        ]);
        final exit = groups.putIfAbsent('onTriggerExit(other)', () => []);
        if (exit.isNotEmpty) exit.add(('', null));
        exit.add(('// Row ${index + 1}: $label (ends)', row.id));
        exit.add(('$list.remove(other);', row.id));
        lines.add(('$list.removeWhere((o) => !o.alive || !o.enabled);', row.id));
        if (perSecond) {
          lines.add(('$tick += dt;', row.id));
          lines.add(('if ($tick >= 1 && $list.isNotEmpty) {', row.id));
          lines.add(('  $tick = 0;', row.id));
          lines.add(('  for (var other in $list) {', row.id));
          body(2);
          lines.add(('  }', row.id));
          lines.add(('}', row.id));
        } else {
          lines.add(('for (var other in $list) {', row.id));
          body(1);
          lines.add(('}', row.id));
        }
      case 'event.every':
        final v = '_every_${row.id}';
        String seconds;
        try {
          seconds = renderSlot(event.slot('seconds')!, row.event.args['seconds']);
        } on SlotRenderError catch (e) {
          problems.add(GenerationProblem(row.event.id, e.message));
          continue;
        }
        state.add('var $v = 0.0;');
        lines.add(('$v += dt;', row.id));
        lines.add(('if ($v >= $seconds) {', row.id));
        lines.add(('  $v -= $seconds;', row.id));
        body(1);
        lines.add(('}', row.id));
      case 'event.reaches':
        // Fires when the value arrives at the target from either side (counting
        // up or down), never just because it already is past it.
        final was = '_was_${row.id}', now = '_now_${row.id}';
        String value, target;
        try {
          value = renderSlot(event.slot('value')!, row.event.args['value'], gameValues: games, logicValues: logicValues, catalog: cat);
          target = renderSlot(event.slot('target')!, row.event.args['target'], gameValues: games, logicValues: logicValues, catalog: cat);
        } on SlotRenderError catch (e) {
          problems.add(GenerationProblem(row.event.id, e.message));
          continue;
        }
        state.add('var $was = null;');
        lines.add(('var $now = $value;', row.id));
        lines.add(('if ($was != null && (($was < $target && $now >= $target) || ($was > $target && $now <= $target))) {', row.id));
        body(1);
        lines.add(('}', row.id));
        lines.add(('$was = $now;', row.id));
      case 'event.stateBecomes':
        // Fires on the frame the value becomes the state, and on the first
        // frame when it already is (`_was` starts as null).
        final was = '_was_${row.id}', now = '_now_${row.id}';
        final value = renderSlot(event.slot('value')!, row.event.args['value'], gameValues: games, logicValues: logicValues);
        final to = renderSlot(event.slot('state')!, row.event.args['state']); // both checked by the guard
        state.add('var $was = null;');
        lines.add(('var $now = $value;', row.id));
        lines.add(('if ($now == $to && $was != $to) {', row.id));
        body(1);
        lines.add(('}', row.id));
        lines.add(('$was = $now;', row.id));
      case 'event.leaves':
        // Fires on the frame it goes from on screen to off it (past [side]),
        // so only after it has been seen.
        final was = '_wasOn_${row.id}', now = '_on_${row.id}';
        final String side;
        try {
          side = renderSlot(event.slot('side')!, row.event.args['side']);
        } on SlotRenderError catch (e) {
          problems.add(GenerationProblem(row.event.id, e.message));
          continue;
        }
        final past = side == 'any side' ? '' : ' && self.offScreen(${emberString(side)})';
        state.add('var $was = false;');
        lines.add(('var $now = self.onScreen;', row.id));
        lines.add(('if ($was && !$now$past) {', row.id));
        body(1);
        lines.add(('}', row.id));
        lines.add(('$was = $now;', row.id));
      default:
        if (guard.isEmpty) {
          body(0);
        } else {
          lines.add(('if ($guard) {', row.id));
          body(1);
          lines.add(('}', row.id));
        }
    }
  }

  // Player controls: their state, then one move per frame after all rows,
  // then the "When it jumps" rows (they need to know if it jumped).
  if (controls != null) {
    final patrol = platform && patrols;
    state.insertAll(0, [
      ...platform ? const ['var _ctlRun = 0;', 'var _ctlJumpHeld = false;', 'var _ctlJumpPressed = false;'] : const ['var _ctlWalk = vec(0, 0);'],
      if (patrol) ...const ['var _patrolDir = -1;', 'var _patrolOn = false;'],
    ]);
    final move = [...platform ? _platformMove : _topDownMove];
    // The patrol turns right after the move, where its wall and ledge are known.
    if (patrol) move.insertAll(2, _patrolTurn);
    final lines = groups.putIfAbsent('onUpdate(dt)', () => []);
    if (lines.isNotEmpty) lines.add(('', null));
    lines.addAll([for (final l in move) (l, null)]);
    if (jumpRows.isNotEmpty) lines.addAll([('', null), ...jumpRows]);
  }

  // Assemble
  final out = <_Line>[('// Generated by Ember from $logicName. Edit it in the Logic tab.', null)];
  if (doc.values.isNotEmpty) {
    out.add(('', null));
    for (final v in doc.values) {
      out.add(('var ${v.name} = ${_literal(v.initial)};', null));
    }
  }
  if (state.isNotEmpty) {
    out.add(('', null));
    for (final s in state) {
      out.add((s, null));
    }
  }
  final callbacks = [..._callbackOrder.where(groups.containsKey), ...groups.keys.where((k) => !_callbackOrder.contains(k))];
  for (final cb in callbacks) {
    out.add(('', null));
    out.add(('void $cb {', null));
    for (final (text, element) in groups[cb]!) {
      out.add((text.isEmpty ? '' : '  $text', element));
    }
    out.add(('}', null));
  }

  final map = <int, String>{};
  for (var i = 0; i < out.length; i++) {
    final e = out[i].$2;
    if (e != null) map[i + 1] = e;
  }
  return GeneratedScript('${out.map((l) => l.$1).join('\n')}\n', map, problems);
}
