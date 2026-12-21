import 'package:flutter_test/flutter_test.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/logic/text_parts.dart';
import 'package:ember_engine/scripting/game_values.dart';

const logicNames = {'best', 'lives'};
const gameNames = {'score', 'state', 'lives'};

TextFieldParse parse(String field) => parseTextField(field, logicNames: logicNames, gameNames: gameNames);

void main() {
  group('parsing the Text field', () {
    test('[score] is a value, the rest is text', () {
      final r = parse('Score [score]!');
      expect(r.error, isNull);
      expect(r.parts, [const TextPiece('Score '), const ValuePiece('score', isGame: true), const TextPiece('!')]);
    });

    test('[[ is a plain [, and ] alone is plain', () {
      final r = parse('a [[b] c');
      expect(r.error, isNull);
      expect(r.parts, [const TextPiece('a [b] c')]);
    });

    test('an unknown [x] is an error that names it', () {
      expect(parse('Hi [x]').error, 'There is no value called x');
      expect(parse('Hi [score (game)] [best (game)]').error, contains('best'));
    });

    test('a [ that is not closed, an empty [] and bad digits are errors', () {
      expect(parse('Score [score').error, isNotNull);
      expect(parse('Score []').error, isNotNull);
      expect(parse('Score [score:3]').error, isNotNull);
      expect(parse('Score [score:x]').error, isNotNull);
    });

    test('a logic value wins over a game value of the same name', () {
      expect(parse('[lives]').parts, [const ValuePiece('lives', isGame: false)]);
    });

    test('(game) forces the game value', () {
      expect(parse('[lives (game)]').parts, [const ValuePiece('lives', isGame: true)]);
    });

    test('[score:1] sets digits; :0 is the default', () {
      expect(parse('[score:1]').parts, [const ValuePiece('score', isGame: true, digits: 1)]);
      expect(parse('[lives (game):2]').parts, [const ValuePiece('lives', isGame: true, digits: 2)]);
      expect(parse('[best:0]').parts, [const ValuePiece('best', isGame: false)]);
    });

    test('newlines, \$ and { are only text', () {
      expect(parse('a\n\$x {y}').parts, [const TextPiece('a\n\$x {y}')]);
    });
  });

  group('formatting the Text field', () {
    test('values as [name], [ as [[, round trip through the parser', () {
      final parts = [
        const TextPiece('GAME OVER [1]\n'),
        const ValuePiece('score', isGame: true),
        const TextPiece(' '),
        const ValuePiece('lives', isGame: true, digits: 1),
        const ValuePiece('best', isGame: false, digits: 2),
      ];
      final field = partsToField(parts, logicNames: logicNames);
      expect(field, 'GAME OVER [[1]\n[score] [lives (game):1][best:2]');
      expect(parse(field).parts, parts);
    });
  });

  group('saving', () {
    test('no values → plain {text}; values → {parts}, texts joined, empty texts dropped', () {
      expect(textSlotValue([const TextPiece('a'), const TextPiece('b')]), {'text': 'ab'});
      expect(textSlotValue([]), {'text': ''});
      expect(textSlotValue([const TextPiece('a'), const TextPiece(''), const TextPiece('b'), const ValuePiece('best', isGame: false, digits: 1)]), {
        'parts': [
          {'text': 'ab'},
          {'logic': 'best', 'digits': 1},
        ],
      });
    });

    test('a part needs exactly one of game/logic, and its name must be text', () {
      expect(textPartOf({'game': 5, 'logic': 'best'}), isNull);
      expect(textPartOf({'game': 'score', 'logic': 7}), isNull);
      expect(textPartOf({'game': 'a', 'logic': 'b'}), isNull);
      expect(textPartOf({'game': 5}), isNull);
      expect(textPartOf({'logic': 'best', 'digits': 1}), const ValuePiece('best', isGame: false, digits: 1));
      expect(textPartsOf({
        'parts': [
          {'game': 5, 'logic': 'best'},
        ],
      }), isNull);
    });

    test('reading stored parts back', () {
      expect(textPartsOf({'text': 'hi'}), [const TextPiece('hi')]);
      expect(textPartsOf({'game': 'score'}), [const ValuePiece('score', isGame: true)]);
      expect(textPartsOf({
        'parts': [
          {'text': 'x'},
          {'logic': 'best', 'digits': 2},
        ],
      }), [const TextPiece('x'), const ValuePiece('best', isGame: false, digits: 2)]);
      expect(textPartsOf({'parts': 'nope'}), isNull);
      expect(textPartsOf({'formula': '1 + 1'}), isNull);
      expect(textPartsOf(5), isNull);
    });
  });

  group('showing', () {
    test('pill text: quoted, [name] for values, ⏎ for newlines, cut at 40 with …', () {
      expect(textPartsDisplay([const TextPiece('Score '), const ValuePiece('score', isGame: true)]), '"Score [score]"');
      expect(textPartsDisplay([const TextPiece('GAME OVER\n\nScore '), const ValuePiece('score', isGame: true)]), '"GAME OVER⏎⏎Score [score]"');
      final long = textPartsDisplay([const TextPiece('GAME OVER\n\nScore '), const ValuePiece('score', isGame: true), const TextPiece('    Best and a lot more')]);
      expect(long, '"GAME OVER⏎⏎Score [score]    Best and a l…"');
    });

    test('a number that is not finite previews as it is', () {
      expect(formatTextValue(double.infinity, GameValueType.number, 0), 'Infinity');
      expect(formatTextValue(double.nan, GameValueType.number, 1), 'NaN');
      expect(formatTextValue('abc', GameValueType.number, 0), 'abc');
    });

    test('preview uses starting values: numbers rounded or with digits, text as is', () {
      final preview = textPreview(
        [
          const TextPiece('S '),
          const ValuePiece('score', isGame: true),
          const TextPiece(' B '),
          const ValuePiece('best', isGame: false, digits: 1),
          const TextPiece(' '),
          const ValuePiece('state', isGame: true),
        ],
        logic: const [LogicValue(name: 'best', type: GameValueType.number, initial: 7.26)],
        game: const [
          GameValue(name: 'score', type: GameValueType.number, initial: 12.6),
          GameValue(name: 'state', type: GameValueType.text, initial: 'ready'),
        ],
      );
      expect(preview, 'S 13 B 7.3 ready');
    });
  });
}
