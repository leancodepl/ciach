/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/report/annotations.dart';
import 'package:ciach/src/report/gitlab_report.dart';
import 'package:test/scaffolding.dart';

import '../support/findings.dart';

void main() {
  group('gitlabReport', () {
    List<Map<String, Object?>> issues(FinderResult result) => [
      ...(jsonDecode(gitlabReport(annotationsOf(result, pathPrefix: 'app')))
              as List<Object?>)
          .cast(),
    ];

    List<Object?> fingerprints(List<UnusedDeclaration> unused) => [
      for (final issue in issues(resultWith(unused))) issue['fingerprint'],
    ];

    test('emits one Code Quality issue per finding', () {
      final [unused, docOnly] = issues(
        resultWith([decl()], docOnly: [decl(name: 'docOnlyThing', line: 9)]),
      );
      check(unused).deepEquals({
        'description': "Unused function 'foo'",
        'check_name': 'unused-declaration',
        'fingerprint': Condition.it<Object?>()..isA<String>(),
        'severity': 'minor',
        'location': {
          'path': 'app/lib/a.dart',
          'lines': {'begin': 3},
        },
      });
      check(docOnly)['severity'].equals('info');
    });

    test('keeps a fingerprint when only the line changes', () {
      check(fingerprints([decl(line: 30)])).deepEquals(fingerprints([decl()]));
    });

    test(
      'fingerprints each finding with the FNV-1a hash of its check, file, message and occurrence',
      () {
        // The 64-bit FNV-1a hashes of "unused-declaration\napp/lib/a.dart\n
        // Unused function 'foo'\n0" and of the same key ending in "\n1".
        check(
          fingerprints([decl(), decl(line: 8)]),
        ).deepEquals(['e9950029aa4ba6ac', 'e9950129aa4ba85f']);
      },
    );

    test('puts a finding without a line on the first one', () {
      final [issue] = issues(
        resultWith(const [], problems: [problem(line: null, column: null)]),
      );
      check(issue['location']).isA<Map<Object?, Object?>>().deepEquals({
        'path': 'app/lib/a.dart',
        'lines': {'begin': 1},
      });
    });

    test('is an empty list when nothing is found', () {
      check(issues(resultWith(const []))).isEmpty;
    });
  });
}
