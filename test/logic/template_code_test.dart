import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ember_engine/logic/logic_files.dart';
import 'package:ember_engine/templates/flappy_blocks.dart';
import 'package:ember_engine/templates/platformer_blocks.dart';
import 'package:ember_engine/templates/tap_blocks.dart';

/// Iteration 6 renamed every label. Labels are display-only: the code every
/// template logic turns into must stay the same, apart from its `// Row N:`
/// comments.
///
/// The goldens in goldens/templates are the pre-iteration-6 baseline: they
/// were captured from the generator before any label changed (commit
/// 067514d). Never capture them again: rewritten goldens would prove
/// nothing. A real change to the code a template makes belongs in that
/// template's own tests.
void main() {
  final templates = {
    'Flappy': flappyBlocksFiles,
    'Platformer': platformerBlocksFiles,
    'Tap': tapBlocksFiles,
  };

  String withoutRowComments(String s) =>
      s.replaceAll('\r\n', '\n').split('\n').where((l) => !RegExp(r'^\s*// Row \d+: ').hasMatch(l)).join('\n');

  for (final MapEntry(key: template, value: build) in templates.entries) {
    test('1. $template: every logic makes the same code apart from row comments, and the same rows', () {
      final files = build();
      final logics = files.keys.where(LogicFiles.isLogicFile).toList()..sort();
      expect(logics, isNotEmpty);
      for (final f in logics) {
        final script = File('test/logic/goldens/templates/$template-${LogicFiles.scriptOf(f)}');
        final rows = File('test/logic/goldens/templates/$template-$f');
        expect(withoutRowComments(files[LogicFiles.scriptOf(f)]!), withoutRowComments(script.readAsStringSync()), reason: '$template $f code');
        expect(files[f], rows.readAsStringSync().replaceAll('\r\n', '\n'), reason: '$template $f rows are stored the same');
      }
    });
  }
}
