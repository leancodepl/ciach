/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/removal.dart';

/// The `//` comments on the lines above removed code: which ones go with it,
/// and which ones stay and are reported.
void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = .systemTemp.createTempSync('ciach_remover_comments_test_');
  });

  tearDown(() {
    tempDir.deleteSync(recursive: true);
  });

  /// Writes [content] to `lib.dart`, removes [decls], and checks that the
  /// file then holds [leaves] and that the comment blocks that stay start on
  /// [keptCommentLines].
  void expectRemoval(
    String content,
    List<UnusedDeclaration> decls, {
    required String leaves,
    required List<int> keptCommentLines,
    List<RangeComments> rangeComments = const [],
  }) {
    final file = File(p.join(tempDir.path, 'lib.dart'))
      ..writeAsStringSync(content);
    final result = removeDeclarations(
      decls,
      tempDir.path,
      rangeComments: rangeComments,
    );
    expect(file.readAsStringSync(), leaves);
    expect([
      for (final left in result.leftComments) left.line,
    ], keptCommentLines);
  }

  UnusedDeclaration function(int line) =>
      decl(startLine: line, startColumn: 0, endLine: line, endColumn: 11);

  test(
    'removes an `// ignore:` comment on the first line with the code below it',
    () {
      expectRemoval(
        '''
// ignore: x
void a() {}
void b() {}
''',
        [function(1)],
        leaves: 'void b() {}\n',
        keptCommentLines: const [],
      );
    },
  );

  test('keeps a plain comment on the first line and reports it', () {
    expectRemoval(
      '''
// About a.
void a() {}
void b() {}
''',
      [function(1)],
      leaves: '// About a.\nvoid b() {}\n',
      keptCommentLines: [1],
    );
  });

  test(
    'reports only the comment block directly above, not one that a blank line separates',
    () {
      expectRemoval(
        '''
// Far.

// Near.
void a() {}
void b() {}
''',
        [function(3)],
        leaves: '''
// Far.

// Near.
void b() {}
''',
        keptCommentLines: [3],
      );
    },
  );

  test(
    'reports a comment that starts right where the code removed above it ends',
    () {
      expectRemoval(
        '''
void a() {}
// About b.
void b() {}
void c() {}
''',
        [function(0), function(2)],
        leaves: '// About b.\nvoid c() {}\n',
        keptCommentLines: [1],
      );
    },
  );

  group('a pair of range comments', () {
    for (final (opening, closing) in const [
      ('// coverage:ignore-start', '// coverage:ignore-end'),
      ('// dart format off', '// dart format on'),
      ('//cSpell:disable', '//cSpell:enable'),
      ('// spell-checker: disable', '// cspell:enable'),
    ]) {
      test('goes with all the code in it: `$opening`', () {
        expectRemoval(
          '''
$opening
void a() {}

void b() {}
$closing
void c() {}
''',
          [function(1), function(3)],
          leaves: 'void c() {}\n',
          keptCommentLines: const [],
        );
      });
    }

    test('goes from the end of a file without a final line break', () {
      expectRemoval(
        '''
void a() {}
// dart format off
void b() {}
// dart format on''',
        [function(2)],
        leaves: 'void a() {}\n',
        keptCommentLines: const [],
      );
    });

    test('goes with the pair around it when that is left empty too', () {
      expectRemoval(
        '''
// coverage:ignore-start
// dart format off
void a() {}
// dart format on
// coverage:ignore-end
void b() {}
''',
        [function(2)],
        leaves: 'void b() {}\n',
        keptCommentLines: const [],
      );
    });

    test('goes when its opening comment is in the removed code', () {
      expectRemoval(
        '''
class A {
  // coverage:ignore-start
}
// coverage:ignore-end
void b() {}
''',
        [decl(startLine: 0, startColumn: 0, endLine: 2, endColumn: 1)],
        leaves: 'void b() {}\n',
        keptCommentLines: const [],
      );
    });

    test('goes with an `// ignore:` above it, and a plain comment stays', () {
      expectRemoval(
        '''
// About a.
// ignore: x
// coverage:ignore-start
void a() {}
// coverage:ignore-end
void b() {}
''',
        [function(3)],
        leaves: '// About a.\nvoid b() {}\n',
        keptCommentLines: [1],
      );
    });

    for (final (place, kept) in const [
      ('before', 1),
      ('between', 2),
      ('after', 3),
    ]) {
      test('stays around code $place the removed code', () {
        expectRemoval(
          '''
// dart format off
void a() {}
void b() {}
void c() {}
// dart format on
''',
          [
            for (final line in [1, 2, 3])
              if (line != kept) function(line),
          ],
          leaves:
              '''
// dart format off
void ${' abc'[kept]}() {}
// dart format on
''',
          keptCommentLines: const [],
        );
      });
    }

    test('stays around a comment that stays', () {
      expectRemoval(
        '''
// cspell:disable
// Zażółć.
void a() {}
// cspell:enable
void b() {}
''',
        [function(2)],
        leaves: '''
// cspell:disable
// Zażółć.
// cspell:enable
void b() {}
''',
        keptCommentLines: [2],
      );
    });

    test('stays when it had nothing in it before the removal', () {
      expectRemoval(
        '''
// dart format off
// dart format on
void a() {}
void b() {}
''',
        [function(2)],
        leaves: '''
// dart format off
// dart format on
void b() {}
''',
        keptCommentLines: const [],
      );
    });

    for (final (earlier, opening, closing) in const [
      ('// dart format off', '// dart format off', '// dart format on'),
      (
        'void x() {} // cspell:disable',
        '// cspell:disable',
        '// cspell:enable',
      ),
      ('// spell-checker:disable', '// cspell:disable', '// cspell:enable'),
      ('// cSpell: disable', '// cspell:disable', '// cspell:enable'),
      ('/* cspell:disable */', '// cspell:disable', '// cspell:enable'),
      (
        '// coverage:ignore-start generated',
        '// coverage:ignore-start',
        '// coverage:ignore-end',
      ),
    ]) {
      test('stays when its range starts earlier, at `$earlier`', () {
        expectRemoval(
          '''
$earlier
void a() {}
$opening
void b() {}
$closing
void c() {}
''',
          [function(3)],
          leaves:
              '''
$earlier
void a() {}
$opening
$closing
void c() {}
''',
          keptCommentLines: const [],
        );
      });
    }

    test('stays when the range starts at the end of a line of code', () {
      expectRemoval(
        '''
void a() {} // coverage:ignore-start
void b() {}
// coverage:ignore-end
''',
        [function(1)],
        leaves: '''
void a() {} // coverage:ignore-start
// coverage:ignore-end
''',
        keptCommentLines: const [],
      );
    });

    test('goes when `cspell:disable-next-line` comes before it', () {
      expectRemoval(
        '''
// cspell:disable-next-line
void a() {}
// cspell:disable
void b() {}
// cspell:enable
''',
        [function(3)],
        leaves: '// cspell:disable-next-line\nvoid a() {}\n',
        keptCommentLines: const [],
      );
    });

    // The `(` checks that the text isn't read as a pattern.
    const custom = '''
// #region (
void a() {}
void b() {}
// #endregion (
void c() {}
''';
    final region = RangeComments(start: '#region (', end: '#endregion (');

    test('goes when the project lists it', () {
      expectRemoval(
        custom,
        [function(1), function(2)],
        leaves: 'void c() {}\n',
        keptCommentLines: const [],
        rangeComments: [region],
      );
    });

    test('stays and is not reported when the project lists it', () {
      expectRemoval(
        custom,
        [function(1), function(4)],
        leaves: '''
// #region (
void b() {}
// #endregion (
''',
        keptCommentLines: const [],
        rangeComments: [region],
      );
    });

    test('stays and is reported when the project does not list it', () {
      expectRemoval(
        custom,
        [function(1), function(2)],
        leaves: '''
// #region (
// #endregion (
void c() {}
''',
        keptCommentLines: [1],
      );
    });
  });
}
