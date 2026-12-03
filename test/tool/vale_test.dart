/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:test/test.dart';

import '../../tool/vale.dart';

void main() {
  group('`CommentProse.fromDart`', () {
    test('joins `///` comments on consecutive lines into one paragraph', () {
      final prose = CommentProse.fromDart('''
/// Returns the first
/// line.
///
/// Then a second paragraph.
void f() {}
''');
      expect(prose.markdown, '''
Returns the first
line.

Then a second paragraph.
''');
    });

    test(
      'separates comments that a line of code, a marker change or a trailing comment splits',
      () {
        final prose = CommentProse.fromDart('''
/// A doc comment.
// A plain comment.
void f() {
  // Before code.
  g();
  // After code.
  g(); // Trailing.
  // Below a trailing comment.
}
''');
        expect(prose.markdown, '''
A doc comment.

A plain comment.

Before code.

After code.

Trailing.

Below a trailing comment.
''');
      },
    );

    test('keeps the indentation after the marker and one space', () {
      final prose = CommentProse.fromDart('''
/// A list:
/// - first,
///   continued.
///
///     code();
void f() {}
''');
      expect(prose.markdown, '''
A list:
- first,
  continued.

    code();
''');
    });

    test(
      'leaves out `ignore`, `ignore_for_file` and `dart format` comments',
      () {
        final prose = CommentProse.fromDart('''
// dart format off
// ignore_for_file: type=lint

// The reason.
// ignore: some_lint
void f() {}
''');
        expect(prose.markdown, 'The reason.\n');
      },
    );

    test('leaves out an `AI-Provenance` header in line or block comments', () {
      for (final header in const [
        '''
// AI-Provenance:
//   model: some-model
''',
        '''
/*
 * AI-Provenance:
 *   model: some-model
 */
''',
      ]) {
        expect(
          CommentProse.fromDart('''
$header
/// Kept.
void f() {}
''').markdown,
          'Kept.\n',
        );
      }
    });

    test('strips the `/*`, `*` and `*/` of a block comment', () {
      final prose = CommentProse.fromDart('''
/* First line,
 * second line. */
void f() {}
''');
      expect(prose.markdown, 'First line,\nsecond line.\n');
    });

    test('reads no comments from a file without any', () {
      expect(CommentProse.fromDart('void f() {}\n').markdown, '');
    });

    test('leaves out an empty block comment', () {
      expect(CommentProse.fromDart('/**/\n// Kept.\n').markdown, 'Kept.\n');
    });
  });

  group('`CommentProse.dartPosition`', () {
    test('returns the position in the Dart file of a Markdown character', () {
      final prose = CommentProse.fromDart('''
void f() {}

  /// First.
  ///  Indented teh.
  g(); // Trailing teh.
''');
      // `teh` starts at column 11 of ` Indented teh.`, the second Markdown
      // line, and at column 10 of `Trailing teh.`, the fourth.
      expect(prose.dartPosition(2, 11), (line: 4, column: 17));
      expect(prose.dartPosition(4, 10), (line: 5, column: 20));
    });

    test(
      'counts a character outside the Basic Multilingual Plane as one Markdown column and two Dart columns',
      () {
        final prose = CommentProse.fromDart('// 😀 teh\n');
        expect(prose.dartPosition(1, 3), (line: 1, column: 7));
      },
    );

    test('maps the lines of a block comment', () {
      final prose = CommentProse.fromDart('''
/* First,
 * teh second. */
''');
      expect(prose.dartPosition(2, 1), (line: 2, column: 4));
    });
  });
}
