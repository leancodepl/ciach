/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/source/dart_syntax.dart';
import 'package:test/test.dart';

void main() {
  group('lineCommentsIn', () {
    test('lists the `//` comments outside strings and block comments', () {
      const src = '''
a(); // one
/* // not */ 'b // not';
/// two''';
      expect(lineCommentsIn(src), [
        (offset: 5, text: '// one'),
        (offset: src.indexOf('/// two'), text: '/// two'),
      ]);
    });

    test('ends a comment before its line break', () {
      expect(lineCommentsIn('// a\r\n// b\n').map((c) => c.text), [
        '// a',
        '// b',
      ]);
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

      expect(
        {
          for (final string in strings)
            string: lineCommentsIn(
              'final s = $string; // c',
            ).map((comment) => comment.text).toList(),
        },
        {
          for (final string in strings) string: ['// c'],
        },
      );
    });
  });

  test('`parseDart` reads code of an older language version', () {
    expect(parseDart('void f(final int x) {}').errors, isEmpty);
    expect(parseDart('void f(final int x) {').errors, isNotEmpty);
  });

  test('`parseDart` reads primary constructors', () {
    expect(
      parseDart('class A(final int x) { this : super.named(); }').errors,
      isEmpty,
    );
  });
}
