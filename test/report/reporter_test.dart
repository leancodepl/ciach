/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'dart:convert';

import 'package:ciach/src/report/azure_report.dart';
import 'package:ciach/src/report/checkstyle_report.dart';
import 'package:ciach/src/report/github_report.dart';
import 'package:ciach/src/report/json_report.dart';
import 'package:ciach/src/report/sarif_report.dart';
import 'package:ciach/src/report/teamcity_report.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

import '../support/findings.dart';

void main() {
  group('azureReport', () {
    test('emits one task.logissue warning per finding, doc-only too', () {
      final out = azureReport(
        resultWith(
          [decl()],
          docOnly: [decl(name: 'docOnlyThing', line: 9)],
          emptyFiles: ['lib/blank.dart'],
        ),
        pathPrefix: 'app',
      );
      expect(out, '''
##vso[task.logissue type=warning;sourcepath=app/lib/a.dart;linenumber=3;columnnumber=5]Unused declaration: Unused function 'foo'
##vso[task.logissue type=warning;sourcepath=app/lib/blank.dart;linenumber=1;columnnumber=1]Empty file: Has nothing but comments and library, import or part-of directives
##vso[task.logissue type=warning;sourcepath=app/lib/a.dart;linenumber=9;columnnumber=5]Referenced only from a doc comment: function 'docOnlyThing' has no code references, only a dartdoc link
''');
    });

    test('escapes percent signs, semicolons and brackets', () {
      final out = azureReport(
        resultWith([decl(name: '50%', filePath: 'lib/a;b].dart')]),
      );
      expect(out, contains('sourcepath=lib/a%3Bb%5D.dart;'));
      expect(out, contains("Unused function '50%AZP25'"));
    });

    test('leaves out the position a problem lacks', () {
      final out = azureReport(
        resultWith(
          const [],
          problems: [problem(line: null, column: null, name: null)],
        ),
      );
      expect(
        out,
        '##vso[task.logissue type=warning;sourcepath=lib/a.dart]Could not analyze: '
        'Could not find the references; kept. '
        'Cause: Null check operator used on a null value\n',
      );
    });

    test('produces no output when nothing is found', () {
      expect(azureReport(resultWith(const [])), isEmpty);
    });
  });

  group('teamCityReport', () {
    test('declares each inspection type once, before its first use', () {
      final out = teamCityReport(
        resultWith(
          [decl(), decl(name: 'bar', line: 7)],
          docOnly: [decl(name: 'docOnlyThing', line: 9)],
        ),
        pathPrefix: 'app',
      );
      expect(out, '''
##teamcity[inspectionType id='ciach.unused-declaration' name='Unused declaration' category='ciach' description='Unused declaration']
##teamcity[inspection typeId='ciach.unused-declaration' message='Unused function |'foo|'' file='app/lib/a.dart' line='3' SEVERITY='WARNING']
##teamcity[inspection typeId='ciach.unused-declaration' message='Unused function |'bar|'' file='app/lib/a.dart' line='7' SEVERITY='WARNING']
##teamcity[inspectionType id='ciach.doc-only' name='Referenced only from a doc comment' category='ciach' description='Referenced only from a doc comment']
##teamcity[inspection typeId='ciach.doc-only' message='function |'docOnlyThing|' has no code references, only a dartdoc link' file='app/lib/a.dart' line='9' SEVERITY='WEAK WARNING']
''');
    });

    test('escapes bars, brackets and newlines', () {
      final out = teamCityReport(
        resultWith([decl(name: 'a|b', hint: '[x]\ny')]),
      );
      expect(out, contains("message='Unused function |'a||b|' — |[x|]|ny'"));
    });

    test('escapes the Unicode line breaks', () {
      final out = teamCityReport(
        resultWith([decl(hint: 'a\u0085b\u2028c\u2029d')]),
      );
      expect(out, contains('a|xb|lc|pd'));
    });

    test('leaves out the line a problem lacks', () {
      final out = teamCityReport(
        resultWith(
          const [],
          problems: [problem(line: null, column: null, name: null)],
        ),
      );
      expect(out, isNot(contains('line=')));
      expect(out, contains("file='lib/a.dart' SEVERITY='WARNING'"));
    });

    test('produces no output when nothing is found', () {
      expect(teamCityReport(resultWith(const [])), isEmpty);
    });
  });

  group('sarifReport', () {
    test('lists every rule and one result per finding', () {
      final log =
          jsonDecode(
                sarifReport(
                  resultWith(
                    [decl()],
                    docOnly: [decl(name: 'docOnlyThing', line: 9)],
                  ),
                  pathPrefix: 'app',
                ),
              )
              as Map<String, Object?>;
      expect(log['version'], '2.1.0');
      final [run as Map<String, Object?>] = log['runs']! as List<Object?>;
      final driver =
          (run['tool']! as Map<String, Object?>)['driver']!
              as Map<String, Object?>;
      expect(driver['name'], 'ciach');
      expect(
        [
          for (final rule in driver['rules']! as List<Object?>)
            (rule! as Map<String, Object?>)['id'],
        ],
        [
          'unused-declaration',
          'empty-file',
          'doc-only',
          'test-only',
          'recovered-reference',
          'not-analyzed',
        ],
      );
      expect(run['results'], [
        {
          'ruleId': 'unused-declaration',
          'ruleIndex': 0,
          'level': 'warning',
          'message': {'text': "Unused function 'foo'"},
          'locations': [
            {
              'physicalLocation': {
                'artifactLocation': {'uri': 'app/lib/a.dart'},
                'region': {'startLine': 3, 'startColumn': 5},
              },
            },
          ],
        },
        {
          'ruleId': 'doc-only',
          'ruleIndex': 2,
          'level': 'note',
          'message': {
            'text':
                "function 'docOnlyThing' has no code references, only a dartdoc link",
          },
          'locations': [
            {
              'physicalLocation': {
                'artifactLocation': {'uri': 'app/lib/a.dart'},
                'region': {'startLine': 9, 'startColumn': 5},
              },
            },
          ],
        },
      ]);
    });

    test('percent-encodes the uri', () {
      final out = sarifReport(
        resultWith([decl(filePath: 'lib/my widget#1.dart')]),
      );
      expect(out, contains('"uri": "lib/my%20widget%231.dart"'));
    });

    test('leaves out the region a problem lacks', () {
      final log =
          jsonDecode(
                sarifReport(
                  resultWith(
                    const [],
                    problems: [problem(line: null, column: null)],
                  ),
                ),
              )
              as Map<String, Object?>;
      expect(jsonEncode(log), isNot(contains('region')));
    });
  });

  group('checkstyleReport', () {
    test('groups the findings by file', () {
      final out = checkstyleReport(
        resultWith(
          [decl(), decl(name: 'bar', filePath: 'lib/b.dart', line: 7)],
          docOnly: [decl(name: 'docOnlyThing', line: 9)],
        ),
        pathPrefix: 'app',
      );
      expect(out, """
<?xml version="1.0" encoding="UTF-8"?>
<checkstyle version="4.3">
  <file name="app/lib/a.dart">
    <error line="3" column="5" severity="warning" message="Unused function 'foo'" source="ciach.unused-declaration"/>
    <error line="9" column="5" severity="info" message="function 'docOnlyThing' has no code references, only a dartdoc link" source="ciach.doc-only"/>
  </file>
  <file name="app/lib/b.dart">
    <error line="7" column="5" severity="warning" message="Unused function 'bar'" source="ciach.unused-declaration"/>
  </file>
</checkstyle>
""");
    });

    /// The `name` of the only file and the `message` of its only error.
    ({String name, String message}) nameAndMessage(String out) {
      final file = XmlDocument.parse(out).findAllElements('file').single;
      return (
        name: file.getAttribute('name')!,
        message: file.findElements('error').single.getAttribute('message')!,
      );
    }

    test('escapes markup', () {
      final out = checkstyleReport(
        resultWith([decl(name: 'a<b>&"c"', filePath: 'lib/a&b.dart')]),
      );
      expect(nameAndMessage(out), (
        name: 'lib/a&b.dart',
        message: """Unused function 'a<b>&"c"'""",
      ));
    });

    test('keeps whitespace and drops what XML cannot hold', () {
      final out = checkstyleReport(resultWith([decl(hint: 'a\r\n\tb\x1Bc')]));
      expect(out, isNot(contains('&#x1B;')));
      expect(nameAndMessage(out).message, endsWith('a\r\n\tbc'));
    });

    test('has no files when nothing is found', () {
      expect(checkstyleReport(resultWith(const [])), '''
<?xml version="1.0" encoding="UTF-8"?>
<checkstyle version="4.3"/>
''');
    });
  });

  test('githubReport joins the hint and the dead referrer with dashes', () {
    final out = githubReport(
      resultWith([
        decl(hint: 'a hint', onlyReferencedFrom: [root]),
      ]),
    );
    expect(
      out,
      contains(
        "::Unused function 'foo' — a hint — only referenced from dead _root (lib/a.dart:1)",
      ),
    );
  });

  test('jsonReport lists every dead referrer', () {
    final json =
        jsonDecode(
              jsonReport(
                resultWith([
                  decl(onlyReferencedFrom: [root, other]),
                ]),
              ),
            )
            as Map<String, Object?>;
    final unused = json['unused']! as List<Object?>;
    expect((unused.single! as Map)['onlyReferencedFrom'], [
      {'qualifiedName': '_root', 'file': 'lib/a.dart', 'line': 1},
      {'qualifiedName': '_other', 'file': 'lib/b.dart', 'line': 7},
    ]);
  });

  group('jsonReport', () {
    test('reports unused, docOnly and testOnly as separate arrays', () {
      final json =
          jsonDecode(
                jsonReport(
                  resultWith(
                    [decl(name: 'trulyDead')],
                    docOnly: [decl(name: 'onlyLinkedFromDocs')],
                    testOnly: [decl(name: 'onlyCalledFromTests')],
                  ),
                ),
              )
              as Map<String, Object?>;
      final summary = json['summary']! as Map<String, Object?>;
      expect(summary['unusedCount'], 1);
      expect(summary['docOnlyCount'], 1);
      expect(summary['testOnlyCount'], 1);
      final unused = json['unused']! as List<Object?>;
      final docOnly = json['docOnly']! as List<Object?>;
      final testOnly = json['testOnly']! as List<Object?>;
      expect((unused.single! as Map<String, Object?>)['name'], 'trulyDead');
      expect(
        (docOnly.single! as Map<String, Object?>)['name'],
        'onlyLinkedFromDocs',
      );
      expect(
        (testOnly.single! as Map<String, Object?>)['name'],
        'onlyCalledFromTests',
      );
    });

    test('includes recovered references as a warnings array', () {
      final json =
          jsonDecode(
                jsonReport(
                  resultWith(const [], recoveredReferences: [warning()]),
                ),
              )
              as Map<String, Object?>;
      final warnings = json['warnings']! as List<Object?>;
      final entry = warnings.single! as Map<String, Object?>;
      // `name`/`qualifiedName` mean the same as in `unused[]`.
      expect(entry['name'], 'baz');
      expect(entry['qualifiedName'], 'A.baz');
      expect(entry['file'], 'lib/a.dart');
      expect(entry['line'], 4);
      expect(entry['column'], 7);
      expect(entry['usageFile'], 'lib/b.dart');
      expect(entry['usageLine'], 9);
      expect(entry['usageColumn'], 2);
      expect(entry['message'], contains('used at lib/b.dart:9:2'));
    });

    test('lists the empty files and counts them', () {
      final json =
          jsonDecode(
                jsonReport(
                  resultWith(
                    const [],
                    emptyFiles: ['lib/blank.dart'],
                    emptyVariants: ['lib/web.dart'],
                  ),
                ),
              )
              as Map<String, Object?>;
      final summary = json['summary']! as Map<String, Object?>;
      expect(summary['emptyFileCount'], 1);
      expect(summary['emptyVariantCount'], 1);
      expect(json['emptyFiles'], ['lib/blank.dart']);
      expect(json['emptyVariants'], ['lib/web.dart']);
    });

    test('warnings array is empty when there are no recovered references', () {
      final json =
          jsonDecode(jsonReport(resultWith([decl()]))) as Map<String, Object?>;
      expect(json['warnings'], isEmpty);
    });
  });

  group('problems', () {
    test('json carries them in-band', () {
      final decoded =
          jsonDecode(jsonReport(resultWith(const [], problems: [problem()])))
              as Map<String, Object?>;
      expect(decoded['problems'], [
        {
          'summary': 'Could not find the references; kept.',
          'cause': 'Null check operator used on a null value',
          'file': 'lib/a.dart',
          'line': 3,
          'column': 5,
          'name': 'A.foo',
          'detail': '#0      Foo.bar',
        },
      ]);
    });

    test('github annotates each, with what position is known', () {
      final github = githubReport(
        resultWith(
          const [],
          problems: [problem(), problem(line: null, column: null, name: null)],
        ),
        pathPrefix: 'pkg',
      );
      expect(
        github,
        '::warning file=pkg/lib/a.dart,line=3,col=5,title=Could not analyze'
        "::'A.foo': Could not find the references; kept. "
        'Cause: Null check operator used on a null value\n'
        '::warning file=pkg/lib/a.dart,title=Could not analyze'
        '::Could not find the references; kept. '
        'Cause: Null check operator used on a null value\n',
      );
    });
  });
}
