/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:test/scaffolding.dart';

void main() {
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
