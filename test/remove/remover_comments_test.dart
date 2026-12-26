/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/findings_in_source.dart';
import '../support/package_removal.dart';
import '../support/temp_dir.dart';

/// The `//` comments on the lines above removed code: which ones go with it,
/// and which ones stay and are reported.
void main() {
  /// Removes the first of each code in [removed] from [content], and checks
  /// that this leaves [leaves] and that the comment blocks that stay start on
  /// [keptCommentLines].
  void expectRemoval(
    String content,
    Iterable<String> removed, {
    required String leaves,
    List<int> keptCommentLines = const [],
    List<RangeComments> rangeComments = const [],
  }) {
    final directory = createTempDir()..write('lib.dart', content);
    final result = removeDeclarations(
      [for (final code in removed) findingOf(content, code)],
      directory.path,
      rangeComments: rangeComments,
    );
    check(
      File(p.join(directory.path, 'lib.dart')).readAsStringSync(),
    ).equals(leaves);
    check(result.leftComments).deepEquals([
      for (final line in keptCommentLines) (filePath: 'lib.dart', line: line),
    ]);
  }

  test(
    'removes an `// ignore:` comment on the first line with the code below it',
    () {
      expectRemoval(
        '''
// ignore: x
void a() {}
void b() {}
''',
        ['void a() {}'],
        leaves: 'void b() {}\n',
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
      ['void a() {}'],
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
        ['void a() {}'],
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
        ['void a() {}', 'void b() {}'],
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
          ['void a() {}', 'void b() {}'],
          leaves: 'void c() {}\n',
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
        ['void b() {}'],
        leaves: 'void a() {}\n',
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
        ['void a() {}'],
        leaves: 'void b() {}\n',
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
        const [
          '''
class A {
  // coverage:ignore-start
}''',
        ],
        leaves: 'void b() {}\n',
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
        ['void a() {}'],
        leaves: '// About a.\nvoid b() {}\n',
        keptCommentLines: [1],
      );
    });

    for (final (place, kept) in const [
      ('before', 'void a() {}'),
      ('between', 'void b() {}'),
      ('after', 'void c() {}'),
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
            'void a() {}',
            'void b() {}',
            'void c() {}',
          ].where((code) => code != kept),
          leaves:
              '''
// dart format off
$kept
// dart format on
''',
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
        ['void a() {}'],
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
        ['void a() {}'],
        leaves: '''
// dart format off
// dart format on
void b() {}
''',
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
          ['void b() {}'],
          leaves:
              '''
$earlier
void a() {}
$opening
$closing
void c() {}
''',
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
        ['void b() {}'],
        leaves: '''
void a() {} // coverage:ignore-start
// coverage:ignore-end
''',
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
        ['void b() {}'],
        leaves: '// cspell:disable-next-line\nvoid a() {}\n',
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
        ['void a() {}', 'void b() {}'],
        leaves: 'void c() {}\n',
        rangeComments: [region],
      );
    });

    test('stays and is not reported when the project lists it', () {
      expectRemoval(
        custom,
        ['void a() {}', 'void c() {}'],
        leaves: '''
// #region (
void b() {}
// #endregion (
''',
        rangeComments: [region],
      );
    });

    test('stays and is reported when the project does not list it', () {
      expectRemoval(
        custom,
        ['void a() {}', 'void b() {}'],
        leaves: '''
// #region (
// #endregion (
void c() {}
''',
        keptCommentLines: [1],
      );
    });
  });

  test('reports a comment by its line after the removal', () {
    expectRemoval(
      '''
void a() {}

// About b,
// on two lines.
/// Doc of b.
void b() {}

void c() {}
''',
      ['void a() {}', '/// Doc of b.\nvoid b() {}'],
      leaves: '''

// About b,
// on two lines.

void c() {}
''',
      keptCommentLines: [2],
    );
  });

  test('does not report a comment with a blank line after it', () {
    expectRemoval(
      '''
// Section.

void a() {}

void b() {}
''',
      ['void a() {}'],
      leaves: '''
// Section.


void b() {}
''',
    );
  });

  test('does not report a tool directive or a comment in removed code', () {
    expectRemoval(
      '''
// ciach:ignore-end
// dart format on
void a() {}

class C {
  // About m.
  void m() {}
}

void b() {}
''',
      [
        'void a() {}',
        '''
class C {
  // About m.
  void m() {}
}''',
        'void m() {}',
      ],
      leaves: '''
// ciach:ignore-end
// dart format on


void b() {}
''',
    );
  });

  test(
    'removes the comments that apply to the next line, and reports the rest',
    () {
      expectRemoval(
        '''
void a() {}

// About b.
//ciach:ignore-end
// ignore: unused_element
// expect_lint: some_lint
// cspell:disable-next-line
void _b() {}
''',
        ['void _b() {}'],
        leaves: '''
void a() {}

// About b.
//ciach:ignore-end
''',
        keptCommentLines: [3],
      );
    },
  );

  test('reports a comment by its line once imports of deleted files go', () {
    final (:changes, :result) = removeGone(
      const {
        'lib/empty.dart': '',
        'lib/user.dart': '''
import 'empty.dart';

void a() {}

// About gone.
void gone() {}
''',
      },
      emptyFiles: const ['lib/empty.dart'],
    );
    check(changes).deepEquals({
      'lib/empty.dart': null,
      'lib/user.dart': '''

void a() {}

// About gone.
''',
    });
    check(
      result.leftComments,
    ).deepEquals([(filePath: 'lib/user.dart', line: 4)]);
  });

  test('does not report a comment in a file that is deleted', () {
    final (:changes, :result) = removeGone(const {
      'lib/dead.dart': '''
import 'dart:math';

// About gone.
void gone() {}
''',
    });
    check(changes).deepEquals({'lib/dead.dart': null});
    check(result.leftComments).isEmpty;
  });
}
