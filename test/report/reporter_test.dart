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

import 'package:checks/checks.dart';
import 'package:ciach/src/report/annotations.dart';
import 'package:ciach/src/report/azure_report.dart';
import 'package:ciach/src/report/checkstyle_report.dart';
import 'package:ciach/src/report/json_report.dart';
import 'package:ciach/src/report/sarif_report.dart';
import 'package:ciach/src/report/teamcity_report.dart';
import 'package:test/scaffolding.dart';
import 'package:xml/xml.dart';

import '../support/checks.dart';
import '../support/findings.dart';

void main() {
  group('azureReport', () {
    test('emits one task.logissue warning per finding, doc-only too', () {
      final out = azureReport(
        annotationsOf(
          resultWith(
            [decl()],
            docOnly: [decl(name: 'docOnlyThing', line: 9)],
            emptyFiles: ['lib/blank.dart'],
          ),
          pathPrefix: 'app',
        ),
      );
      check(out).equals('''
##vso[task.logissue type=warning;sourcepath=app/lib/a.dart;linenumber=3;columnnumber=5]Unused declaration: Unused function 'foo'
##vso[task.logissue type=warning;sourcepath=app/lib/blank.dart;linenumber=1;columnnumber=1]Empty file: Has nothing but comments and library, import or part-of directives
##vso[task.logissue type=warning;sourcepath=app/lib/a.dart;linenumber=9;columnnumber=5]Referenced only from a doc comment: function 'docOnlyThing' has no code references, only a dartdoc link
''');
    });

    test('escapes percent signs, semicolons and brackets', () {
      final out = azureReport(
        annotationsOf(
          resultWith([decl(name: '50%', filePath: 'lib/a;b].dart')]),
        ),
      );
      check(out)
        ..contains('sourcepath=lib/a%3Bb%5D.dart;')
        ..contains("Unused function '50%AZP25'");
    });

    test('leaves out the position a problem lacks', () {
      final out = azureReport(
        annotationsOf(
          resultWith(
            const [],
            problems: [problem(line: null, column: null, name: null)],
          ),
        ),
      );
      check(out).equals(
        '##vso[task.logissue type=warning;sourcepath=lib/a.dart]Could not analyze: '
        'Could not find the references; kept. '
        'Cause: Null check operator used on a null value\n',
      );
    });

    test('produces no output when nothing is found', () {
      check(azureReport(annotationsOf(resultWith(const [])))).isEmpty;
    });
  });

  group('teamCityReport', () {
    test('declares each inspection type once, before its first use', () {
      final out = teamCityReport(
        annotationsOf(
          resultWith(
            [decl(), decl(name: 'bar', line: 7)],
            docOnly: [decl(name: 'docOnlyThing', line: 9)],
          ),
          pathPrefix: 'app',
        ),
      );
      check(out).equals('''
##teamcity[inspectionType id='ciach.unused-declaration' name='Unused declaration' category='ciach' description='Unused declaration']
##teamcity[inspection typeId='ciach.unused-declaration' message='Unused function |'foo|'' file='app/lib/a.dart' line='3' SEVERITY='WARNING']
##teamcity[inspection typeId='ciach.unused-declaration' message='Unused function |'bar|'' file='app/lib/a.dart' line='7' SEVERITY='WARNING']
##teamcity[inspectionType id='ciach.doc-only' name='Referenced only from a doc comment' category='ciach' description='Referenced only from a doc comment']
##teamcity[inspection typeId='ciach.doc-only' message='function |'docOnlyThing|' has no code references, only a dartdoc link' file='app/lib/a.dart' line='9' SEVERITY='WEAK WARNING']
''');
    });

    test('escapes bars, brackets and newlines', () {
      final out = teamCityReport(
        annotationsOf(resultWith([decl(name: 'a|b', hint: '[x]\ny')])),
      );
      check(out).contains("message='Unused function |'a||b|' — |[x|]|ny'");
    });

    test('escapes the Unicode line breaks', () {
      final out = teamCityReport(
        annotationsOf(resultWith([decl(hint: 'a\u0085b\u2028c\u2029d')])),
      );
      check(out).contains('a|xb|lc|pd');
    });

    test('leaves out the line a problem lacks', () {
      final out = teamCityReport(
        annotationsOf(
          resultWith(
            const [],
            problems: [problem(line: null, column: null, name: null)],
          ),
        ),
      );
      check(out)
        ..doesNotContain('line=')
        ..contains("file='lib/a.dart' SEVERITY='WARNING'");
    });

    test('produces no output when nothing is found', () {
      check(teamCityReport(annotationsOf(resultWith(const [])))).isEmpty;
    });
  });

  group('sarifReport', () {
    test('lists every rule and one result per finding', () {
      final log = _decode(
        sarifReport(
          annotationsOf(
            resultWith(
              [decl()],
              docOnly: [decl(name: 'docOnlyThing', line: 9)],
            ),
            pathPrefix: 'app',
          ),
        ),
      );
      final [run as Map<String, Object?>] = log['runs']! as List<Object?>;
      final driver =
          (run['tool']! as Map<String, Object?>)['driver']!
              as Map<String, Object?>;
      check((log['version'], driver['name'])).equals(('2.1.0', 'ciach'));
      check(_valuesOf(driver['rules'], 'id')).deepEquals([
        'unused-declaration',
        'empty-file',
        'doc-only',
        'test-only',
        'recovered-reference',
        'not-analyzed',
      ]);
      check(run['results']).isA<Iterable<Object?>>().deepEquals([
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
        annotationsOf(resultWith([decl(filePath: 'lib/my widget#1.dart')])),
      );
      check(out).contains('"uri": "lib/my%20widget%231.dart"');
    });

    test('leaves out the region a problem lacks', () {
      final out = sarifReport(
        annotationsOf(
          resultWith(const [], problems: [problem(line: null, column: null)]),
        ),
      );
      check(out).doesNotContain('region');
    });
  });

  group('checkstyleReport', () {
    test('groups the findings by file', () {
      final out = checkstyleReport(
        annotationsOf(
          resultWith(
            [decl(), decl(name: 'bar', filePath: 'lib/b.dart', line: 7)],
            docOnly: [decl(name: 'docOnlyThing', line: 9)],
          ),
          pathPrefix: 'app',
        ),
      );
      check(out).equals("""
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
        annotationsOf(
          resultWith([decl(name: 'a<b>&"c"', filePath: 'lib/a&b.dart')]),
        ),
      );
      check(nameAndMessage(out)).equals((
        name: 'lib/a&b.dart',
        message: """Unused function 'a<b>&"c"'""",
      ));
    });

    test('keeps whitespace and drops what XML cannot hold', () {
      final out = checkstyleReport(
        annotationsOf(resultWith([decl(hint: 'a\r\n\tb\x1Bc')])),
      );
      check(out).doesNotContain('&#x1B;');
      check(nameAndMessage(out).message).endsWith('a\r\n\tbc');
    });

    test('has no files when nothing is found', () {
      check(checkstyleReport(annotationsOf(resultWith(const [])))).equals('''
<?xml version="1.0" encoding="UTF-8"?>
<checkstyle version="4.3"/>
''');
    });
  });

  group('jsonReport', () {
    test('lists every dead referrer', () {
      final json = _decode(
        jsonReport(
          resultWith([
            decl(onlyReferencedFrom: [root, other]),
          ]),
        ),
      );
      check(_valuesOf(json['unused'], 'onlyReferencedFrom')).deepEquals([
        [
          {'qualifiedName': '_root', 'file': 'lib/a.dart', 'line': 1},
          {'qualifiedName': '_other', 'file': 'lib/b.dart', 'line': 7},
        ],
      ]);
    });

    test('reports unused, docOnly and testOnly as separate arrays', () {
      final json = _decode(
        jsonReport(
          resultWith(
            [decl(name: 'trulyDead')],
            docOnly: [decl(name: 'onlyLinkedFromDocs')],
            testOnly: [decl(name: 'onlyCalledFromTests')],
          ),
        ),
      );
      check(json['summary']).isA<Map<String, Object?>>()
        ..['unusedCount'].equals(1)
        ..['docOnlyCount'].equals(1)
        ..['testOnlyCount'].equals(1);
      check({
        for (final key in ['unused', 'docOnly', 'testOnly'])
          key: _valuesOf(json[key], 'name'),
      }).deepEquals({
        'unused': ['trulyDead'],
        'docOnly': ['onlyLinkedFromDocs'],
        'testOnly': ['onlyCalledFromTests'],
      });
    });

    test('lists the recovered references as warnings', () {
      final json = _decode(
        jsonReport(resultWith(const [], recoveredReferences: [warning()])),
      );
      check(json['warnings']).isA<Iterable<Object?>>().deepEquals([
        {
          // `name` and `qualifiedName` mean the same as in `unused`.
          'name': 'baz',
          'qualifiedName': 'A.baz',
          'container': 'A',
          'file': 'lib/a.dart',
          'line': 4,
          'column': 7,
          'usageFile': 'lib/b.dart',
          'usageLine': 9,
          'usageColumn': 2,
          'message':
              'used at lib/b.dart:9:2, but the Dart analyzer did not report this reference (find-references returned none); recovered via definition — likely a Dart SDK find-references bug',
        },
      ]);
    });

    test('has an empty list of warnings without recovered references', () {
      final json = _decode(jsonReport(resultWith([decl()])));
      check(json['warnings']).isA<List<Object?>>().isEmpty;
    });

    test('lists the empty files and counts them', () {
      final json = _decode(
        jsonReport(
          resultWith(
            const [],
            emptyFiles: ['lib/blank.dart'],
            emptyVariants: ['lib/web.dart'],
          ),
        ),
      );
      check(json)
        ..['summary'].isA<Map<String, Object?>>().which(
          .it()
            ..['emptyFileCount'].equals(1)
            ..['emptyVariantCount'].equals(1),
        )
        ..['emptyFiles'].isA<Iterable<Object?>>().deepEquals(['lib/blank.dart'])
        ..['emptyVariants'].isA<Iterable<Object?>>().deepEquals([
          'lib/web.dart',
        ]);
    });

    test('lists the problems', () {
      final json = _decode(
        jsonReport(resultWith(const [], problems: [problem()])),
      );
      check(json['problems']).isA<Iterable<Object?>>().deepEquals([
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
  });
}

Map<String, Object?> _decode(String json) =>
    jsonDecode(json) as Map<String, Object?>;

/// Returns the value of [key] in each object of the JSON array [objects].
List<Object?> _valuesOf(Object? objects, String key) => [
  for (final object in objects! as List<Object?>)
    (object! as Map<String, Object?>)[key],
];
