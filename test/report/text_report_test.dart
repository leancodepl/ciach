/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/report/style.dart';
import 'package:ciach/src/report/text_report.dart';
import 'package:test/test.dart';

import '../support/findings.dart';

void main() {
  group('textReport', () {
    test('separates columns and notes with two spaces', () {
      final out = textReport(
        resultWith([
          decl(
            removalBlocked: true,
            hint: 'a hint',
            onlyReferencedFrom: [root, other],
          ),
        ]),
      );
      expect(
        out,
        contains(
          '  3:5  function  foo  (public)'
          '  (unsafe to auto-remove — remove manually)'
          '  (a hint)'
          '  (only referenced from dead _root (lib/a.dart:1) and 1 more)\n',
        ),
      );
    });

    test('adds nothing after the visibility of a plain finding', () {
      final out = textReport(resultWith([decl()]));
      expect(out, contains('  3:5  function  foo  (public)\n'));
    });

    test('separates recovered references by file, like findings', () {
      final out = textReport(
        resultWith(
          const [],
          recoveredReferences: [
            warning(),
            warning(name: 'qux', filePath: 'lib/c.dart', line: 12),
          ],
        ),
      );
      expect(
        out,
        contains('''
lib/a.dart
  4:7  A.baz  used at lib/b.dart:9:2

lib/c.dart
  12:7  A.qux  used at lib/b.dart:9:2

'''),
      );
    });

    test('lists doc-only findings in a separate, labeled section', () {
      final out = textReport(
        resultWith(
          [decl(name: 'trulyDead')],
          docOnly: [decl(name: 'onlyLinkedFromDocs')],
        ),
      );
      expect(out, contains('trulyDead'));
      expect(out, contains('onlyLinkedFromDocs'));
      expect(out, contains('not counted, never removed'));
      // The doc-only entry appears after the "not counted..." label, not
      // mixed into the unused listing above it.
      expect(out.indexOf('not counted'), greaterThan(out.indexOf('trulyDead')));
    });

    test(
      'omits the doc-only section entirely when there is nothing to show',
      () {
        final out = textReport(resultWith([decl()]));
        expect(out, isNot(contains('doc comment')));
      },
    );

    test('pads the kinds of one file to the longest kind', () {
      final out = textReport(
        resultWith([decl(), decl(name: 'Bar', kind: .class$, line: 9)]),
      );
      expect(
        out,
        contains('''
lib/a.dart
  3:5  function  foo  (public)
  9:5  class     Bar  (public)
'''),
      );
    });

    test("pads the positions of one file's recovered references", () {
      final out = textReport(
        resultWith(
          const [],
          recoveredReferences: [
            warning(),
            warning(name: 'qux', line: 12),
          ],
        ),
      );
      expect(
        out,
        contains('''
lib/a.dart
  4:7   A.baz  used at lib/b.dart:9:2
  12:7  A.qux  used at lib/b.dart:9:2
'''),
      );
    });

    test('counts the files that the findings are in', () {
      final out = textReport(
        resultWith([decl(), decl(name: 'bar', filePath: 'lib/b.dart')]),
      );
      expect(out, contains('Found 2 unused declarations in 2 files'));
    });

    test('gives the run time in seconds, to one decimal', () {
      final out = textReport(
        resultWith(const [], elapsed: const .new(minutes: 1)),
      );
      expect(out, endsWith(', 60.0s)'));
    });
  });

  group('textReport sections', () {
    test('lays out every section below the findings, and counts them', () {
      final text = textReport(
        resultWith(
          [
            decl(name: 'dangling'),
            decl(name: '_private', line: 18, isPrivate: true),
          ],
          docOnly: [decl(name: 'docOnly', line: 41)],
          testOnly: [
            decl(name: 'testOnly', line: 52),
            decl(
              name: 'onlyTestOnlyCodeCalls',
              line: 60,
              onlyReferencedFrom: [
                (qualifiedName: 'testOnly', filePath: 'lib/a.dart', line: 52),
              ],
            ),
          ],
          emptyFiles: ['lib/blank.dart', 'lib/zero.dart'],
          emptyVariants: ['lib/web.dart'],
          recoveredReferences: [warning()],
          problems: [
            problem(filePath: 'lib/b.dart', line: 65, column: 11),
            problem(
              summary: 'Could not read these files; nothing reported.',
              cause: 'Permission denied',
              filePath: 'lib/secret.dart',
              line: null,
              column: null,
              name: null,
              detail: null,
            ),
          ],
        ),
      );
      expect(
        text,
        '''
lib/a.dart
  3:5   function  dangling  (public)
  18:5  function  _private  (private)

Empty files (3) · nothing but comments and library, import or part-of directives
lib/blank.dart
lib/web.dart  (a conditional-import variant: remove its `if` clause and the file by hand)
lib/zero.dart

Referenced only from doc comments (1) · not counted, never removed
lib/a.dart
  41:5  function  docOnly  (public)

Used only in tests (2) · not counted, never removed
lib/a.dart
  52:5  function  testOnly  (public)
  60:5  function  onlyTestOnlyCodeCalls  (public)  (only referenced from test-only testOnly (lib/a.dart:52))

Recovered references (1) · missed by find-references; kept
lib/a.dart
  4:7  A.baz  used at lib/b.dart:9:2

Not analyzed (2) · the analysis failed here
  Could not find the references; kept.
    Null check operator used on a null value
    lib/b.dart
      65:11  A.foo
  Could not read these files; nothing reported.
    Permission denied
    lib/secret.dart
  Likely a Dart SDK bug; -v shows the stack traces.

Found 2 unused declarations in 1 file (scanned 3 files, 10 declarations, 1.0s) · 3 empty files · 1 doc-only · 2 test-only · 1 recovered · 2 not analyzed''',
      );
    });

    test('leaves out the sections with nothing in them', () {
      final text = textReport(resultWith(const []));
      expect(
        text,
        'No unused declarations found (scanned 3 files, 10 declarations, 1.0s)',
      );
    });

    test(
      'lists the first few of a cause unless verbose, which adds the stack',
      () {
        final result = resultWith(
          const [],
          problems: [for (var i = 1; i <= 3; i++) problem(line: i)],
        );
        final short = textReport(result, maxListed: 2);
        expect(short, contains('      2:5  A.foo'));
        expect(short, isNot(contains('      3:5  A.foo')));
        expect(short, contains('    … and 1 more (-v lists them all)'));
        expect(short, contains('-v shows the stack traces'));

        final verbose = textReport(result, verbose: true, maxListed: 2);
        expect(verbose, contains('      3:5  A.foo'));
        expect(verbose, contains('    Stack trace of the first:'));
        expect(verbose, contains('      #0      Foo.bar'));
        expect(verbose, isNot(contains('-v')));
      },
    );

    test(
      'pads the positions of problems, and puts one without a column on column 1',
      () {
        final text = textReport(
          resultWith(
            const [],
            problems: [problem(column: null), problem(line: 65, column: 11)],
          ),
        );
        expect(
          text,
          contains('''
    lib/a.dart
      3:1    A.foo
      65:11  A.foo
'''),
        );
      },
    );

    test('points to the stack traces only when a problem has one', () {
      final text = textReport(
        resultWith(const [], problems: [problem(detail: null)]),
      );
      expect(text, isNot(contains('stack traces')));
    });

    test(
      'colors the heading of recovered references as a caution, and the heading of empty files plainly',
      () {
        final text = textReport(
          resultWith(
            const [],
            emptyFiles: ['lib/blank.dart'],
            recoveredReferences: [warning()],
          ),
          style: const .new(enabled: true),
        );
        expect(text, startsWith('\x1b[1mEmpty files (1)\x1b[22m '));
        expect(
          text,
          contains('\x1b[33m\x1b[1mRecovered references (1)\x1b[22m\x1b[39m'),
        );
      },
    );

    test('colors by role', () {
      const style = Style(enabled: true);
      expect(
        textReport(resultWith(const []), style: style),
        startsWith(
          '\x1b[32mNo unused declarations found\x1b[39m \x1b[2m(scanned',
        ),
      );
      final text = textReport(
        resultWith([decl()], problems: [problem()]),
        style: style,
      );
      // A caution heading, a failure's cause, the findings as attention.
      expect(text, contains('\x1b[33m\x1b[1mNot analyzed (1)\x1b[22m\x1b[39m'));
      expect(
        text,
        contains('\x1b[31mNull check operator used on a null value\x1b[39m'),
      );
      expect(
        text,
        contains('\x1b[1m\x1b[33mFound 1 unused declaration in 1 file'),
      );
    });
  });

  group('removalReport', () {
    test('says what was removed, left and deleted, with the hints it took', () {
      final text = removalReport(
        const .new(
          filesChanged: 2,
          deletedFiles: [(filePath: 'lib/empty.dart', unlinkedFrom: [])],
        ),
        removed: 3,
        blocked: 1,
        notes: ['Foo._: prefer `abstract final class`'],
      );
      expect(text, '''
Removed 3 unused declarations from 2 files. 1 left in place — unsafe to auto-remove. Run `dart format` to tidy up spacing.
Deleted 1 empty file:
  lib/empty.dart
Note: Foo._: prefer `abstract final class`''');
    });

    test('says that one declaration was removed, in the singular', () {
      final text = removalReport(
        const .new(filesChanged: 1, deletedFiles: []),
        removed: 1,
      );
      expect(
        text,
        'Removed 1 unused declaration from 1 file. Run `dart format` to tidy up spacing.',
      );
    });

    test('leaves out the declarations when only empty files went', () {
      final text = removalReport(
        const .new(
          filesChanged: 0,
          deletedFiles: [(filePath: 'lib/blank.dart', unlinkedFrom: [])],
        ),
      );
      expect(text, '''
Run `dart format` to tidy up spacing.
Deleted 1 empty file:
  lib/blank.dart''');
    });

    test('lists the empty files it kept and the files that name them', () {
      final text = removalReport(
        const .new(
          filesChanged: 1,
          deletedFiles: [],
          keptFiles: [
            (
              filePath: 'lib/dead.dart',
              namedIn: ['pkgs/app/lib/app.dart', 'pkgs/web/lib/web.dart'],
            ),
          ],
        ),
        removed: 1,
      );
      expect(text, '''
Removed 1 unused declaration from 1 file. Run `dart format` to tidy up spacing.
Kept 1 empty file because files outside the scanned package name it in an import, export or doc import:
  lib/dead.dart
    pkgs/app/lib/app.dart
    pkgs/web/lib/web.dart''');
    });

    test('lists the empty files that a deferred import names', () {
      final text = removalReport(
        const .new(
          filesChanged: 1,
          deletedFiles: [],
          deferredFiles: [
            (filePath: 'lib/dead.dart', namedIn: ['bin/main.dart']),
          ],
        ),
        removed: 1,
      );
      expect(text, '''
Removed 1 unused declaration from 1 file. Run `dart format` to tidy up spacing.
Kept 1 empty file because deferred imports name it. To delete it, remove those imports and all uses of their prefixes, such as `loadLibrary()`:
  lib/dead.dart
    bin/main.dart''');
    });

    test('lists the empty declarations it kept', () {
      final text = removalReport(
        const .new(filesChanged: 2, deletedFiles: []),
        removed: 2,
        emptied: [
          (filePath: 'lib/a.dart', name: 'Painter'),
          (filePath: 'lib/b.dart', name: 'Parsing'),
        ],
      );
      expect(text, '''
Removed 2 unused declarations from 2 files. Run `dart format` to tidy up spacing.
Left 2 declarations empty because other code still uses them:
  Painter (lib/a.dart)
  Parsing (lib/b.dart)''');
    });

    test('lists the comments it kept above removed code', () {
      final text = removalReport(
        const .new(
          filesChanged: 1,
          deletedFiles: [],
          leftComments: [
            (filePath: 'lib/a.dart', line: 3),
            (filePath: 'lib/a.dart', line: 9),
          ],
        ),
        removed: 2,
      );
      expect(text, '''
Removed 2 unused declarations from 1 file. Run `dart format` to tidy up spacing.
Kept 2 comments that sat right above removed code. Check whether each still belongs:
  lib/a.dart:3
  lib/a.dart:9''');
    });

    test('says so when the user declined', () {
      expect(removalReport(null), 'Skipped removal.');
    });
  });
}
