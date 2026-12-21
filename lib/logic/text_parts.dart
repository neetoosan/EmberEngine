/// "Text with values": a text slot value made of typed text and game/logic
/// values, stored as `{"parts": [{"text": "Score "}, {"game": "score"}]}`.
///
/// Pure Dart (no Flutter) so the parser and formatter can be unit tested:
/// the Text editor shows values as `[name]` in its field, and saving parses
/// the field back into parts.
library;

import '../scripting/game_values.dart';
import 'rows_model.dart';

/// One piece of a text with values.
sealed class TextPart {
  const TextPart();
  Map<String, Object?> toJson();
}

/// Typed text. Only ever data: `{`, `[` and `$` are plain characters.
class TextPiece extends TextPart {
  final String text;
  const TextPiece(this.text);

  @override
  Map<String, Object?> toJson() => {'text': text};

  @override
  bool operator ==(Object other) => other is TextPiece && other.text == text;
  @override
  int get hashCode => text.hashCode;
  @override
  String toString() => 'TextPiece($text)';
}

/// A game or logic value, printed with [digits] decimals when it is a number
/// (0 = rounded to a whole number).
class ValuePiece extends TextPart {
  final String name;
  final bool isGame;
  final int digits;
  const ValuePiece(this.name, {required this.isGame, this.digits = 0});

  @override
  Map<String, Object?> toJson() => {isGame ? 'game' : 'logic': name, if (digits != 0) 'digits': digits};

  @override
  bool operator ==(Object other) => other is ValuePiece && other.name == name && other.isGame == isGame && other.digits == digits;
  @override
  int get hashCode => Object.hash(name, isGame, digits);
  @override
  String toString() => 'ValuePiece(${isGame ? 'game' : 'logic'} $name, $digits)';
}

/// The digits a value can be shown with.
const textDigits = [0, 1, 2];

/// Reads one stored part, or null when it is malformed (not an object, an
/// unknown key, or digits other than 0, 1 or 2).
TextPart? textPartOf(Object? json) {
  if (json is! Map) return null;
  final keys = json.keys.toSet();
  if (keys.length == 1 && json['text'] is String) return TextPiece(json['text'] as String);
  final isGame = keys.contains('game');
  if (isGame == keys.contains('logic')) return null; // exactly one of them
  if (!keys.every((k) => k == 'game' || k == 'logic' || k == 'digits')) return null;
  final name = json[isGame ? 'game' : 'logic'];
  if (name is! String) return null;
  final d = json['digits'] ?? 0;
  if (d is! num || d != d.roundToDouble() || !textDigits.contains(d.toInt())) return null;
  return ValuePiece(name, isGame: isGame, digits: d.toInt());
}

/// The parts of a slot value that is text: `{'parts': …}` or plain
/// `{'text': …}`. Null for anything else, or for malformed parts.
List<TextPart>? textPartsOf(Object? value) {
  if (value is! Map) return null;
  if (value.containsKey('parts')) {
    final list = value['parts'];
    if (list is! List) return null;
    final out = <TextPart>[];
    for (final p in list) {
      final part = textPartOf(p);
      if (part == null) return null;
      out.add(part);
    }
    return out;
  }
  if (value['text'] != null) return [TextPiece('${value['text']}')];
  if (value['game'] is String) return [ValuePiece(value['game'] as String, isGame: true)];
  if (value['logic'] is String) return [ValuePiece(value['logic'] as String, isGame: false)];
  return null;
}

/// The slot value to save for [parts]: plain `{'text': …}` when there are no
/// values (so files without values stay as they always were), otherwise
/// `{'parts': […]}` with neighbouring texts joined.
Map<String, Object?> textSlotValue(List<TextPart> parts) {
  final joined = <TextPart>[];
  for (final p in parts) {
    if (p is TextPiece && p.text.isEmpty) continue;
    if (p is TextPiece && joined.isNotEmpty && joined.last is TextPiece) {
      joined[joined.length - 1] = TextPiece((joined.last as TextPiece).text + p.text);
    } else {
      joined.add(p);
    }
  }
  if (joined.every((p) => p is TextPiece)) return {'text': joined.map((p) => (p as TextPiece).text).join()};
  return {'parts': [for (final p in joined) p.toJson()]};
}

/// How a value is written in the Text editor's field: `[name]`, with
/// ` (game)` when a logic value of the same name would otherwise win, and
/// `:1`/`:2` for digits.
String valueToken(ValuePiece v, {Set<String> logicNames = const {}}) =>
    '[${v.name}${v.isGame && logicNames.contains(v.name) ? ' (game)' : ''}${v.digits == 0 ? '' : ':${v.digits}'}]';

/// The Text editor's field text for [parts]: values as `[name]`, a typed
/// `[` as `[[`.
String partsToField(List<TextPart> parts, {Set<String> logicNames = const {}}) => parts
    .map((p) => switch (p) {
          TextPiece(:final text) => text.replaceAll('[', '[['),
          final ValuePiece v => valueToken(v, logicNames: logicNames),
        })
    .join();

/// What parsing the Text editor's field gave: the parts, or the first error.
class TextFieldParse {
  final List<TextPart> parts;
  final String? error;
  const TextFieldParse(this.parts, [this.error]);
}

/// Parses the Text editor's field:
/// - `[x]` is the logic value x if there is one, else the game value x;
/// - `[x (game)]` is always the game value x;
/// - `[x:1]` / `[x:2]` show 1 or 2 decimals;
/// - `[[` is a plain `[`.
/// An unknown value or a `[` that is not closed is an error.
TextFieldParse parseTextField(String field, {required Set<String> logicNames, required Set<String> gameNames}) {
  final parts = <TextPart>[];
  final text = StringBuffer();
  void flush() {
    if (text.isNotEmpty) parts.add(TextPiece(text.toString()));
    text.clear();
  }

  var i = 0;
  while (i < field.length) {
    final c = field[i];
    if (c != '[') {
      text.write(c);
      i++;
      continue;
    }
    if (i + 1 < field.length && field[i + 1] == '[') {
      text.write('[');
      i += 2;
      continue;
    }
    final close = field.indexOf(']', i + 1);
    if (close < 0) return TextFieldParse(parts, 'A [ is not closed. Type [[ for a plain [.');
    var inner = field.substring(i + 1, close).trim();
    var forceGame = false;
    var digits = 0;
    final colon = inner.lastIndexOf(':');
    if (colon >= 0) {
      final d = int.tryParse(inner.substring(colon + 1).trim());
      if (d == null || !textDigits.contains(d)) return TextFieldParse(parts, 'After ":" type 1 or 2 (the decimals to show).');
      digits = d;
      inner = inner.substring(0, colon).trim();
    }
    if (inner.endsWith('(game)')) {
      forceGame = true;
      inner = inner.substring(0, inner.length - '(game)'.length).trim();
    }
    if (inner.isEmpty) return TextFieldParse(parts, 'Type a value name between [ and ].');
    final ValuePiece value;
    if (!forceGame && logicNames.contains(inner)) {
      value = ValuePiece(inner, isGame: false, digits: digits);
    } else if (gameNames.contains(inner)) {
      value = ValuePiece(inner, isGame: true, digits: digits);
    } else {
      return TextFieldParse(parts, forceGame ? 'There is no game value called $inner' : 'There is no value called $inner');
    }
    flush();
    parts.add(value);
    i = close + 1;
  }
  flush();
  return TextFieldParse(parts);
}

/// The short form shown on a block's pill: quoted text, `[name]` for values,
/// ⏎ for newlines, cut at about [max] characters with "…".
String textPartsDisplay(List<TextPart> parts, {int max = 40}) {
  final s = parts
      .map((p) => switch (p) {
            TextPiece(:final text) => text,
            ValuePiece(:final name) => '[$name]',
          })
      .join()
      .replaceAll('\r\n', '⏎')
      .replaceAll(RegExp('[\r\n]'), '⏎');
  final chars = s.runes.toList();
  final cut = chars.length > max ? '${String.fromCharCodes(chars.take(max))}…' : s;
  return '"$cut"';
}

/// How a value prints in a running game: numbers rounded (or with
/// [digits] decimals), texts and flags as they are.
String formatTextValue(Object? value, GameValueType? type, int digits) {
  if (type == GameValueType.number && value is num && value.isFinite) {
    return digits == 0 ? '${value.round()}' : value.toStringAsFixed(digits);
  }
  return '${value ?? ''}';
}

/// The text as it would show with every value at its starting value.
String textPreview(List<TextPart> parts, {required List<LogicValue> logic, required List<GameValue> game}) {
  final b = StringBuffer();
  for (final p in parts) {
    switch (p) {
      case TextPiece(:final text):
        b.write(text);
      case ValuePiece(:final name, :final isGame, :final digits):
        if (isGame) {
          final g = game.where((v) => v.name == name).firstOrNull;
          b.write(g == null ? '[$name]' : formatTextValue(g.initial, g.type, digits));
        } else {
          final l = logic.where((v) => v.name == name).firstOrNull;
          b.write(l == null ? '[$name]' : formatTextValue(l.initial, l.type, digits));
        }
    }
  }
  return b.toString();
}
