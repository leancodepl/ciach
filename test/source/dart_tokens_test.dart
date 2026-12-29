/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:petitparser/reflection.dart';
import 'package:test/scaffolding.dart';

void main() {
  test("petitparser's linter finds nothing in the grammar", () {
    check(linter(dartGrammar)).isEmpty;
  });

  group('`lineComments`', () {
    test('lists the `//` comments outside strings and block comments', () {
      const src = '''
a(); // one
/* // not */ 'b // not';
/// two''';
      check(DartTokens.of(src).lineComments).deepEquals([
        (offset: 5, text: '// one'),
        (offset: src.indexOf('/// two'), text: '/// two'),
      ]);
    });

    test('ends a comment before its line break', () {
      check(
        DartTokens.of('// a\r\n// b\n').lineComments.map((c) => c.text),
      ).deepEquals(['// a', '// b']);
    });

    test('finds only the comment after a string that looks like code', () {
      const strings = [
        r"'${{'a': 1}}'",
        r"'${'}'}'",
        r"""'${"'"}'""",
        r"'${'\''}'",
        r"r'${'",
        r"r'C:\'",
        r"'\' // not'",
        r"""'${r"\"}'""",
        r"'${a /* ' } */}'",
        "'''a' // not'''",
      ];

      check({
        for (final string in strings)
          string: DartTokens.of(
            'final s = $string; // c',
          ).lineComments.map((comment) => comment.text).toList(),
      }).deepEquals({
        for (final string in strings) string: ['// c'],
      });
    });
  });

  test('`text` is the value of a string or of a part of it', () {
    List<String> texts(String source) => [
      for (final token in DartTokens.of(source).all) ?token.text,
    ];
    const strings = {
      "x = 'a';": ['a'],
      r"'a\n\'\$\\';": ["a\n'\$\\"],
      r"'\u00e9\u{1F600}\x41';": ['é😀A'],
      r"'\u{FFFFFF}';": ['u{FFFFFF}'],
      r"r'\u00e9';": [r'\u00e9'],
      r"'\x41$x\n';": ["'", 'A', '\n', "'"],
      r"'a/$x/${y}b';": ["'", 'a/', '/', 'b', "'"],
    };

    check({
      for (final source in strings.keys) source: texts(source),
    }).deepEquals(strings);
  });

  test('`beforeBrace` ends at the first `{` outside other brackets', () {
    const expected = {
      'a b { c }': ['a', 'b'],
      '#!/bin/{x}\na {': ['a'],
      '/* { */ a // {\n{': ['a'],
      'a({b}) c {': ['a', '(', '{', 'b', '}', ')', 'c'],
      r"'${{1}}' a {": ['', r'${', '{', '1', '}', '}', '', 'a'],
      'a < b {': ['a', '<', 'b'],
      'a ( b {': ['a', '(', 'b'],
      '} a {': ['}', 'a'],
      '{': <String>[],
      'a;': ['a', ';'],
    };

    check({
      for (final source in expected.keys)
        source: [
          for (final token in DartTokens.beforeBrace(source).all) token.lexeme,
        ],
    }).deepEquals(expected);
  });

  test(
    '`isBalanced` is false for a bracket, string or comment without an end',
    () {
      final expected = {
        'void f(final int x) {}': true,
        'class A(final int x) { this : super.named(); }': true,
        'void f() {': false,
        'void f() }': false,
        'f(])': false,
        "final a = 'b": false,
        r"final a = '${b';": false,
        '/* /* */': false,
        r"final a = '${f('b')} $c';": true,
        '${'a < (' * 100}b${')' * 100}': true,
        '/* ' * 100: false,
      };
      check({
        for (final source in expected.keys)
          source: DartTokens.of(source).isBalanced,
      }).deepEquals(expected);
    },
  );
}
