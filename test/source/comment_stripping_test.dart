/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'package:ciach/src/source/comment_stripping.dart';
import 'package:test/test.dart';

void main() {
  group('stripComments', () {
    test('blanks a // line comment but keeps its length and newline', () {
      const src = 'void f() {} // mentions @override\nvoid g() {}';
      final out = stripComments(src);
      expect(out, isNot(contains('@override')));
      expect(out, contains('void f() {}'));
      expect(out, contains('void g() {}'));
      expect(out.length, src.length);
      expect('\n'.allMatches(out).length, '\n'.allMatches(src).length);
    });

    test('blanks a // comment that runs to EOF with no trailing newline', () {
      const src = 'void f() {}\n// tail @override';
      final out = stripComments(src);
      expect(out, isNot(contains('@override')));
      expect(out, contains('void f() {}'));
      expect(out.length, src.length);
    });

    test('blanks a /// doc comment', () {
      const src = '/// This used to be an @override hook.\nvoid f() {}';
      final out = stripComments(src);
      expect(out, isNot(contains('@override')));
      expect(out, contains('void f() {}'));
    });

    test('blanks a nested, multi-line /* */ block comment', () {
      const src = '/* outer @override /* inner vm:entry-point */ still */\nx';
      final out = stripComments(src);
      expect(out, isNot(contains('@override')));
      expect(out, isNot(contains('vm:entry-point')));
      expect(out.trimRight(), endsWith('x'));
      expect(out.length, src.length);
    });

    test('keeps a real @override annotation', () {
      const src = '@override\nString sound() => "";';
      expect(stripComments(src), contains('@override'));
    });

    test('keeps vm:entry-point inside a @pragma string literal', () {
      const src = "@pragma('vm:entry-point')\nvoid f() {}";
      expect(stripComments(src), contains('vm:entry-point'));
    });

    test('blanks vm:entry-point when it only appears in a comment', () {
      const src = '// was a vm:entry-point\nvoid f() {}';
      expect(stripComments(src), isNot(contains('vm:entry-point')));
    });

    test(
      'keeps a real @freezed but blanks one only mentioned in a comment',
      () {
        expect(stripComments('@freezed\nclass A {}'), contains('@freezed'));
        expect(
          stripComments('/// like @freezed\nclass A {}'),
          isNot(contains('@freezed')),
        );
      },
    );

    test('does not treat // inside a string literal as a comment', () {
      const src = "final s = 'a // @override b';";
      expect(stripComments(src), contains('@override'));
    });

    test('leaves a raw string intact', () {
      const src = r"final p = r'C:\x // @override';";
      expect(stripComments(src), contains('@override'));
    });

    test('leaves an interpolated string intact', () {
      const src = r"final s = '$x // @override';";
      expect(stripComments(src), contains('@override'));
    });

    test('keeps a division and a `/` at the end of the content', () {
      expect(stripComments('a / b /'), 'a / b /');
    });

    test('blanks a `//` at the end of the content', () {
      expect(stripComments('a //'), 'a   ');
    });

    test('blanks a `/**/` comment and one whose text starts with `/`', () {
      expect(stripComments('/**/x /*/ c */y'), '    x         y');
    });

    test('blanks an unterminated block comment to the end of the content', () {
      expect(stripComments('x /* a'), 'x     ');
      expect(stripComments('x /* /'), 'x     ');
      expect(stripComments('x /* *'), 'x     ');
    });
  });

  group('lineComments', () {
    test('lists the `//` comments outside strings and block comments', () {
      const src = '''
a(); // one
/* // not */ 'b // not';
/// two''';
      expect(lineComments(src), [
        (offset: 5, text: '// one'),
        (offset: src.indexOf('/// two'), text: '/// two'),
      ]);
    });
  });

  group('skipCommentsAndWhitespace', () {
    test('returns the first character after comments and whitespace', () {
      const src = ' // a\n /* b */\tx';
      expect(skipCommentsAndWhitespace(src, 0), src.indexOf('x'));
    });

    test('returns the end of content that holds only comments', () {
      expect(skipCommentsAndWhitespace(' // a', 0), 5);
    });
  });

  group('stringLiteralEnd', () {
    test('ends an unterminated single-line string at the newline', () {
      expect(stringLiteralEnd("'abc\nx", 0), 4);
    });

    test('ends an unterminated string at the end of the content', () {
      expect(stringLiteralEnd("'abc", 0), 4);
    });

    test(r'skips a map literal with a string key inside `${…}`', () {
      const src = r"'${{'a': 1}}' // c";
      expect(stringLiteralEnd(src, 0), src.indexOf(' //'));
    });

    test('is `null` where no string starts', () {
      expect(stringLiteralEnd('x', 0), isNull);
      expect(stringLiteralEnd('r', 0), isNull);
      expect(stringLiteralEnd('rx', 0), isNull);
    });

    test('ends an unterminated raw string at the end of the content', () {
      expect(stringLiteralEnd("r'", 0), 2);
    });

    test('skips an escaped quote, but not in a raw string', () {
      expect(stringLiteralEnd(r"'a\'b' x", 0), 6);
      expect(stringLiteralEnd(r"r'a\' x", 0), 5);
    });

    test('ends a triple-quoted string at its closing quotes', () {
      expect(stringLiteralEnd("'''a'b''' x", 0), 9);
    });

    test(
      r'ends `$identifier` at the first character that is not part of it',
      () {
        expect(stringLiteralEnd(r"'$a' x", 0), 4);
        expect(stringLiteralEnd(r"'$' x", 0), 3);
        expect(stringLiteralEnd(r"'$a", 0), 3);
        expect(stringLiteralEnd(r"'$", 0), 2);
      },
    );

    test(
      r'skips `${…}` with a closing brace or a quote in a nested string',
      () {
        expect(stringLiteralEnd(r"'${a}' x", 0), 6);
        expect(stringLiteralEnd(r"'${'}'}' x", 0), 8);
        expect(stringLiteralEnd(r"""'${"'"}' x""", 0), 8);
        expect(stringLiteralEnd(r"'${'\''}' x", 0), 9);
      },
    );

    test(r'skips `${…}` with a raw string that ends in a backslash', () {
      expect(stringLiteralEnd(r"'${r'\'}' x", 0), 9);
      expect(stringLiteralEnd(r"""'${r"\"}' x""", 0), 9);
    });

    test(r'skips `${…}` with a quote or a brace in a comment', () {
      expect(stringLiteralEnd(r"'${a /* it's } */}' x", 0), 19);
      expect(stringLiteralEnd("'\${a // it's }\n}' x", 0), 17);
    });

    test(r'ends an unterminated `${…}` at the end of the content', () {
      expect(stringLiteralEnd(r"'${a", 0), 4);
    });

    test('reads no interpolation in a raw string', () {
      expect(stringLiteralEnd(r"r'${' x}'", 0), 5);
    });
  });

  group('isNextLineDirective', () {
    test('matches `ignore:` in any case', () {
      expect(isNextLineDirective('// IGNORE: avoid_print'), isTrue);
      expect(isNextLineDirective('// a note'), isFalse);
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

      expect({
        for (final (start, end) in accepted.keys)
          (start, end): isAccepted(start, end),
      }, accepted);
    });
  });

  group('previousNonWhitespace and nextNonWhitespace', () {
    test('find the first character of the content', () {
      expect(previousNonWhitespace('a \t\n', 4), 0);
      expect(previousNonWhitespace('ab', 2), 1);
      expect(nextNonWhitespace(' \r a', 0), 3);
    });

    test('are `null` when only whitespace is left', () {
      expect(previousNonWhitespace(' a', 1), isNull);
      expect(nextNonWhitespace('a  ', 1), isNull);
    });
  });
}
