/// The `.rows` file: an object's logic as "When ___ → Do ___" event rows.
///
/// Stored as versioned JSON in `EmberProject.scripts`; turned into Ember
/// Script by `rows_generator.dart`.
library;

import 'dart:convert';

import '../scripting/game_values.dart';

/// One block placed in a row: which catalog block, its slot values, and a
/// stable id (unique within the file) used for glow, problems and undo.
class BlockUse {
  final String id;
  final String blockId;
  final Map<String, Object?> args;

  BlockUse({required this.id, required this.blockId, Map<String, Object?>? args}) : args = args ?? {};

  BlockUse copyWith({Map<String, Object?>? args}) => BlockUse(id: id, blockId: blockId, args: args ?? _copy(this.args));

  Map<String, Object?> toJson() => {'id': id, 'block': blockId, 'args': _copy(args)};

  factory BlockUse.fromJson(Object? json) {
    if (json is! Map) throw const FormatException('block should be an object');
    final id = json['id'], block = json['block'], args = json['args'];
    if (id is! String || block is! String) throw const FormatException('block needs an id and a block name');
    if (!_plainId.hasMatch(id)) throw FormatException('"$id" is not a block id');
    return BlockUse(id: id, blockId: block, args: args is Map ? _copy(args.cast<String, Object?>()) : {});
  }
}

class EventRow {
  final String id;
  BlockUse event;
  List<BlockUse> conditions;

  /// True: any one condition is enough (OR). False: all of them (AND).
  bool anyOf;
  List<BlockUse> actions;

  /// The one-level "Otherwise" sub-row: runs when the conditions fail.
  List<BlockUse> otherwise;
  bool enabled;
  String comment;

  EventRow({
    required this.id,
    required this.event,
    List<BlockUse>? conditions,
    List<BlockUse>? actions,
    List<BlockUse>? otherwise,
    this.anyOf = false,
    this.enabled = true,
    this.comment = '',
  })  : conditions = conditions ?? [],
        actions = actions ?? [],
        otherwise = otherwise ?? [];

  /// Every block in the row, event first.
  Iterable<BlockUse> get blocks sync* {
    yield event;
    yield* conditions;
    yield* actions;
    yield* otherwise;
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'event': event.toJson(),
        'conditions': [for (final c in conditions) c.toJson()],
        'anyOf': anyOf,
        'actions': [for (final a in actions) a.toJson()],
        'otherwise': [for (final o in otherwise) o.toJson()],
        'enabled': enabled,
        'comment': comment,
      };

  factory EventRow.fromJson(Object? json) {
    if (json is! Map) throw const FormatException('row should be an object');
    final id = json['id'];
    if (id is! String) throw const FormatException('row needs an id');
    if (!_plainId.hasMatch(id)) throw FormatException('"$id" is not a row id');
    List<BlockUse> list(Object? v) => v is List ? [for (final b in v) BlockUse.fromJson(b)] : [];
    return EventRow(
      id: id,
      event: BlockUse.fromJson(json['event']),
      conditions: list(json['conditions']),
      actions: list(json['actions']),
      otherwise: list(json['otherwise']),
      anyOf: json['anyOf'] == true,
      enabled: json['enabled'] != false,
      comment: json['comment'] is String ? json['comment'] as String : '',
    );
  }
}

/// A per-object value (e.g. a coin's speed): a top-level `var` in the
/// generated script, so each object can tune it in the Inspector.
class LogicValue {
  final String name;
  final GameValueType type;
  final Object initial;

  /// A per-object State value (an enemy's patrol / chase), as [GameValue.states].
  final List<String>? states;

  const LogicValue({required this.name, required this.type, required this.initial, this.states});

  bool get isState => states != null;

  Map<String, Object?> toJson() => {'name': name, 'type': type.name, 'initial': initial, if (states != null) 'states': [...states!]};

  factory LogicValue.fromJson(Object? json) {
    final v = GameValue.fromJson(json is Map ? json : const {}); // same rules as game values
    return LogicValue(name: v.name, type: v.type, initial: v.initial, states: v.states);
  }
}

sealed class RowsLoadResult {
  const RowsLoadResult();
}

class RowsLoaded extends RowsLoadResult {
  final RowsDoc doc;
  const RowsLoaded(this.doc);
}

class RowsUnreadable extends RowsLoadResult {
  final String reason;
  const RowsUnreadable(this.reason);
}

class RowsDoc {
  static const String format = 'ember-rows';
  static const int currentVersion = 1;
  final String style = 'rows';

  List<LogicValue> values;
  List<EventRow> rows;
  int nextId;

  RowsDoc({List<LogicValue>? values, List<EventRow>? rows, this.nextId = 1})
      : values = values ?? [],
        rows = rows ?? [];

  /// A new element id, never used before in this file (`b7`, `r8`…).
  String newId(String prefix) => '$prefix${nextId++}';

  RowsDoc copy() => (RowsDoc.parse(jsonEncode(toJson())) as RowsLoaded).doc;

  Map<String, Object?> toJson() => {
        'format': format,
        'version': currentVersion,
        'style': style,
        'nextId': nextId,
        'values': [for (final v in values) v.toJson()],
        'rows': [for (final r in rows) r.toJson()],
      };

  String toJsonText() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// Reads a `.rows` file. Never throws: a file Ember can't read comes back
  /// as [RowsUnreadable] with a reason to show the user.
  static RowsLoadResult parse(String text) {
    Object? json;
    try {
      json = jsonDecode(text);
    } catch (_) {
      return const RowsUnreadable('The file is damaged (it is not valid logic data).');
    }
    if (json is! Map) return const RowsUnreadable('The file is damaged (it is not valid logic data).');
    final version = json['version'];
    if (json['format'] != format || version is! int) {
      return const RowsUnreadable('The file is damaged (it is not an Ember rows file).');
    }
    if (version > currentVersion) {
      return const RowsUnreadable('It was made by a newer version of Ember. Update Ember to open it.');
    }
    if (json['style'] != 'rows') return const RowsUnreadable('It is a Graph logic, not Rows.');
    try {
      final m = migrateRows(json.cast<String, Object?>());
      final values = m['values'], rows = m['rows'], nextId = m['nextId'];
      return RowsLoaded(RowsDoc(
        values: values is List ? [for (final v in values) LogicValue.fromJson(v)] : [],
        rows: rows is List ? [for (final r in rows) EventRow.fromJson(r)] : [],
        nextId: nextId is int && nextId > 0 ? nextId : 1,
      ));
    } on FormatException catch (e) {
      return RowsUnreadable('The file is damaged (${e.message}).');
    } catch (_) {
      return const RowsUnreadable('The file is damaged.');
    }
  }
}

/// Brings an older `.rows` file up to [RowsDoc.currentVersion]. Version 1 is
/// the first format, so there is nothing to change yet.
Map<String, Object?> migrateRows(Map<String, Object?> json) => json;

/// Row and block ids become parts of names in generated code (`_was_r7`),
/// so a file may only hold plain words.
final RegExp _plainId = RegExp(r'^\w+$');

Map<String, Object?> _copy(Map<String, Object?> m) => (jsonDecode(jsonEncode(m)) as Map).cast<String, Object?>();
