/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/report/annotations.dart';
import 'package:ciach/src/report/github_report.dart';
import 'package:test/scaffolding.dart';

import '../support/findings.dart';

void main() {
  group('githubReport', () {
    test('emits one ::warning annotation per finding', () {
      final out = githubReport(
        annotationsOf(
          resultWith([
            decl(),
            decl(
              name: '_bar',
              kind: .field,
              line: 8,
              column: 2,
              isPrivate: true,
              container: 'A',
            ),
          ]),
        ),
      );
      check(out).equals('''
::warning file=lib/a.dart,line=3,col=5,title=Unused declaration::Unused function 'foo'
::warning file=lib/a.dart,line=8,col=2,title=Unused declaration::Unused private field 'A._bar'
''');
    });

    test('prepends pathPrefix for sub-directory scans', () {
      final out = githubReport(
        annotationsOf(resultWith([decl()]), pathPrefix: 'app'),
      );
      check(out).contains('file=app/lib/a.dart,');
    });

    test('prepends nothing for an empty pathPrefix', () {
      final out = githubReport(
        annotationsOf(resultWith([decl()]), pathPrefix: ''),
      );
      check(out).contains('file=lib/a.dart,');
    });

    test('escapes commas in properties and percent signs in the message', () {
      final out = githubReport(
        annotationsOf(
          resultWith([decl(name: '50%', filePath: 'lib/a,b.dart')]),
        ),
      );
      check(out)
        ..contains('file=lib/a%2Cb.dart,')
        ..contains("Unused function '50%25'");
    });

    test('produces no output when nothing is unused', () {
      check(githubReport(annotationsOf(resultWith(const [])))).isEmpty;
    });

    test('emits a lower-severity ::notice for doc-only findings', () {
      final out = githubReport(
        annotationsOf(
          resultWith(const [], docOnly: [decl(name: 'docOnlyThing')]),
        ),
      );
      check(out).equals('''
::notice file=lib/a.dart,line=3,col=5,title=Referenced only from a doc comment::function 'docOnlyThing' has no code references, only a dartdoc link
''');
    });

    test('emits a lower-severity ::notice for test-only findings', () {
      check(
        githubReport(
          annotationsOf(
            resultWith(
              const [],
              testOnly: [
                decl(name: 'testOnlyThing'),
                decl(
                  name: 'helper',
                  line: 9,
                  onlyReferencedFrom: [
                    (
                      qualifiedName: 'testOnlyThing',
                      filePath: 'lib/a.dart',
                      line: 3,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ).equals('''
::notice file=lib/a.dart,line=3,col=5,title=Used only in tests::function 'testOnlyThing' is used only in tests
::notice file=lib/a.dart,line=9,col=5,title=Used only in tests::function 'helper' is used only in tests — only referenced from test-only testOnlyThing (lib/a.dart:3)
''');
    });

    test(
      'emits a ::warning annotation on the first line of each empty file',
      () {
        final out = githubReport(
          annotationsOf(
            resultWith(
              const [],
              emptyFiles: ['lib/blank.dart'],
              emptyVariants: ['lib/web.dart'],
            ),
            pathPrefix: 'app',
          ),
        );
        check(out).equals('''
::warning file=app/lib/blank.dart,line=1,col=1,title=Empty file::Has nothing but comments and library, import or part-of directives
::warning file=app/lib/web.dart,line=1,col=1,title=Empty file::Has nothing but comments and library, import or part-of directives — a conditional-import variant: remove its `if` clause and the file by hand
''');
      },
    );

    test('emits a ::warning annotation for each recovered reference', () {
      final out = githubReport(
        annotationsOf(resultWith(const [], recoveredReferences: [warning()])),
      );
      check(out).equals('''
::warning file=lib/a.dart,line=4,col=7,title=Recovered reference (possible analyzer bug)::'A.baz' used at lib/b.dart:9:2, but the Dart analyzer did not report this reference (find-references returned none); recovered via definition — likely a Dart SDK find-references bug
''');
    });

    test('joins the hint and the dead referrer with dashes', () {
      final out = githubReport(
        annotationsOf(
          resultWith([
            decl(hint: 'a hint', onlyReferencedFrom: [root]),
          ]),
        ),
      );
      check(out).contains(
        "::Unused function 'foo' — a hint — only referenced from dead _root (lib/a.dart:1)",
      );
    });

    test('annotates each problem with the position that is known', () {
      final out = githubReport(
        annotationsOf(
          resultWith(
            const [],
            problems: [
              problem(),
              problem(line: null, column: null, name: null),
            ],
          ),
          pathPrefix: 'pkg',
        ),
      );
      check(out).equals('''
::warning file=pkg/lib/a.dart,line=3,col=5,title=Could not analyze::'A.foo': Could not find the references; kept. Cause: Null check operator used on a null value
::warning file=pkg/lib/a.dart,title=Could not analyze::Could not find the references; kept. Cause: Null check operator used on a null value
''');
    });
  });
}
