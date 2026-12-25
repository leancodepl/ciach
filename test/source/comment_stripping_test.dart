/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/source/comment_stripping.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';

void main() {
  group('stripComments', () {
    test('blanks a // line comment but keeps its length and newline', () {
      const src = 'void f() {} // mentions @override\nvoid g() {}';
      final out = stripComments(src);
      check(out)
        ..doesNotContain('@override')
        ..contains('void f() {}')
        ..contains('void g() {}')
        ..length.equals(src.length);
      check('\n'.allMatches(out).length).equals('\n'.allMatches(src).length);
    });

    test('blanks a // comment that runs to EOF with no trailing newline', () {
      const src = 'void f() {}\n// tail @override';
      final out = stripComments(src);
      check(out)
        ..doesNotContain('@override')
        ..contains('void f() {}')
        ..length.equals(src.length);
    });

    test('blanks a /// doc comment', () {
      const src = '/// This used to be an @override hook.\nvoid f() {}';
      final out = stripComments(src);
      check(out)
        ..doesNotContain('@override')
        ..contains('void f() {}');
    });

    test('blanks a nested, multi-line /* */ block comment', () {
      const src = '/* outer @override /* inner vm:entry-point */ still */\nx';
      final out = stripComments(src);
      check(out)
        ..doesNotContain('@override')
        ..doesNotContain('vm:entry-point')
        ..has('trimRight()', (s) => s.trimRight()).endsWith('x')
        ..length.equals(src.length);
    });

    test('keeps a real @override annotation', () {
      const src = '@override\nString sound() => "";';
      check(stripComments(src)).contains('@override');
    });

    test('keeps vm:entry-point inside a @pragma string literal', () {
      const src = "@pragma('vm:entry-point')\nvoid f() {}";
      check(stripComments(src)).contains('vm:entry-point');
    });

    test('blanks vm:entry-point when it only appears in a comment', () {
      const src = '// was a vm:entry-point\nvoid f() {}';
      check(stripComments(src)).doesNotContain('vm:entry-point');
    });

    test(
      'keeps a real @freezed but blanks one only mentioned in a comment',
      () {
        check(stripComments('@freezed\nclass A {}')).contains('@freezed');
        check(
          stripComments('/// like @freezed\nclass A {}'),
        ).doesNotContain('@freezed');
      },
    );

    test('does not treat // inside a string literal as a comment', () {
      const src = "final s = 'a // @override b';";
      check(stripComments(src)).contains('@override');
    });

    test('leaves a raw string intact', () {
      const src = r"final p = r'C:\x // @override';";
      check(stripComments(src)).contains('@override');
    });

    test('leaves an interpolated string intact', () {
      const src = r"final s = '$x // @override';";
      check(stripComments(src)).contains('@override');
    });

    test('keeps a division and a `/` at the end of the content', () {
      check(stripComments('a / b /')).equals('a / b /');
    });

    test('blanks a `//` at the end of the content', () {
      check(stripComments('a //')).equals('a   ');
    });

    test('blanks a `/**/` comment and one whose text starts with `/`', () {
      check(stripComments('/**/x /*/ c */y')).equals('    x         y');
    });

    test('blanks an unterminated block comment to the end of the content', () {
      check(stripComments('x /* a')).equals('x     ');
      check(stripComments('x /* /')).equals('x     ');
      check(stripComments('x /* *')).equals('x     ');
    });
  });

  group('lineComments', () {
    test('lists the `//` comments outside strings and block comments', () {
      const src = '''
a(); // one
/* // not */ 'b // not';
/// two''';
      check(lineComments(src)).deepEquals([
        (offset: 5, text: '// one'),
        (offset: src.indexOf('/// two'), text: '/// two'),
      ]);
    });
  });

  group('skipCommentsAndWhitespace', () {
    test('returns the first character after comments and whitespace', () {
      const src = ' // a\n /* b */\tx';
      check(skipCommentsAndWhitespace(src, 0)).equals(src.indexOf('x'));
    });

    test('returns the end of content that holds only comments', () {
      check(skipCommentsAndWhitespace(' // a', 0)).equals(5);
    });
  });

  group('stringLiteralEnd', () {
    test('ends an unterminated single-line string at the newline', () {
      check(stringLiteralEnd("'abc\nx", 0)).equals(4);
    });

    test('ends an unterminated string at the end of the content', () {
      check(stringLiteralEnd("'abc", 0)).equals(4);
    });

    test(r'skips a map literal with a string key inside `${…}`', () {
      const src = r"'${{'a': 1}}' // c";
      check(stringLiteralEnd(src, 0)).equals(src.indexOf(' //'));
    });

    test('is `null` where no string starts', () {
      check(stringLiteralEnd('x', 0)).isNull;
      check(stringLiteralEnd('r', 0)).isNull;
      check(stringLiteralEnd('rx', 0)).isNull;
    });

    test('ends an unterminated raw string at the end of the content', () {
      check(stringLiteralEnd("r'", 0)).equals(2);
    });

    test('skips an escaped quote, but not in a raw string', () {
      check(stringLiteralEnd(r"'a\'b' x", 0)).equals(6);
      check(stringLiteralEnd(r"r'a\' x", 0)).equals(5);
    });

    test('ends a triple-quoted string at its closing quotes', () {
      check(stringLiteralEnd("'''a'b''' x", 0)).equals(9);
    });

    test(
      r'ends `$identifier` at the first character that is not part of it',
      () {
        check(stringLiteralEnd(r"'$a' x", 0)).equals(4);
        check(stringLiteralEnd(r"'$' x", 0)).equals(3);
        check(stringLiteralEnd(r"'$a", 0)).equals(3);
        check(stringLiteralEnd(r"'$", 0)).equals(2);
      },
    );

    test(
      r'skips `${…}` with a closing brace or a quote in a nested string',
      () {
        check(stringLiteralEnd(r"'${a}' x", 0)).equals(6);
        check(stringLiteralEnd(r"'${'}'}' x", 0)).equals(8);
        check(stringLiteralEnd(r"""'${"'"}' x""", 0)).equals(8);
        check(stringLiteralEnd(r"'${'\''}' x", 0)).equals(9);
      },
    );

    test(r'skips `${…}` with a raw string that ends in a backslash', () {
      check(stringLiteralEnd(r"'${r'\'}' x", 0)).equals(9);
      check(stringLiteralEnd(r"""'${r"\"}' x""", 0)).equals(9);
    });

    test(r'skips `${…}` with a quote or a brace in a comment', () {
      check(stringLiteralEnd(r"'${a /* it's } */}' x", 0)).equals(19);
      check(stringLiteralEnd("'\${a // it's }\n}' x", 0)).equals(17);
    });

    test(r'ends an unterminated `${…}` at the end of the content', () {
      check(stringLiteralEnd(r"'${a", 0)).equals(4);
    });

    test('reads no interpolation in a raw string', () {
      check(stringLiteralEnd(r"r'${' x}'", 0)).equals(5);
    });
  });

  group('isNextLineDirective', () {
    test('matches `ignore:` in any case', () {
      check(isNextLineDirective('// IGNORE: avoid_print')).isTrue;
      check(isNextLineDirective('// a note')).isFalse;
    });
  });

  group('RangeComments', () {
    test('rejects what is not the text of two different comments', () {
      const accepted = {
        ('a', 'b'): true,
        ('#region', '#endregion'): true,
        ('', 'b'): false,
        ('a', '// b'): false,
        (' a', 'b'): false,
        ('a', 'b '): false,
        ('a', 'b\nc'): false,
        ('a', 'a'): false,
      };
      bool isAccepted(String start, String end) {
        try {
          RangeComments(start: start, end: end);
          return true;
        } on FormatException {
          return false;
        }
      }

      check({
        for (final (start, end) in accepted.keys)
          (start, end): isAccepted(start, end),
      }).deepEquals(accepted);
    });
  });

  group('previousNonWhitespace and nextNonWhitespace', () {
    test('find the first character of the content', () {
      check(previousNonWhitespace('a \t\n', 4)).equals(0);
      check(previousNonWhitespace('ab', 2)).equals(1);
      check(nextNonWhitespace(' \r a', 0)).equals(3);
    });

    test('are `null` when only whitespace is left', () {
      check(previousNonWhitespace(' a', 1)).isNull;
      check(nextNonWhitespace('a  ', 1)).isNull;
    });
  });
}
