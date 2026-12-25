/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/report/gitlab_report.dart';
import 'package:test/scaffolding.dart';

import '../support/findings.dart';

void main() {
  group('gitlabReport', () {
    List<Object?> issues(FinderResult result) =>
        jsonDecode(gitlabReport(result, pathPrefix: 'app')) as List<Object?>;

    test('emits one Code Quality issue per finding', () {
      final [unused, docOnly] = issues(
        resultWith([decl()], docOnly: [decl(name: 'docOnlyThing', line: 9)]),
      );
      check(unused).isA<Map<Object?, Object?>>().deepEquals({
        'description': "Unused function 'foo'",
        'check_name': 'unused-declaration',
        'fingerprint': Condition.it<Object?>()..isA<String>(),
        'severity': 'minor',
        'location': {
          'path': 'app/lib/a.dart',
          'lines': {'begin': 3},
        },
      });
      check(docOnly).isA<Map<Object?, Object?>>()['severity'].equals('info');
    });

    test('keeps a fingerprint when only the line changes', () {
      String fingerprintAt(int line) =>
          (issues(resultWith([decl(line: line)])).single!
                  as Map<String, Object?>)['fingerprint']!
              as String;
      check(fingerprintAt(3)).equals(fingerprintAt(30));
      check(fingerprintAt(3)).matchesPattern(RegExp(r'^[0-9a-f]{16}$'));
    });

    test('tells identical findings in one file apart', () {
      final fingerprints = {
        for (final issue in issues(resultWith([decl(), decl(line: 8)])))
          (issue! as Map<String, Object?>)['fingerprint'],
      };
      check(fingerprints).length.equals(2);
    });

    test(
      'fingerprints each finding with the FNV-1a hash of its check, file, message and occurrence',
      () {
        // The 64-bit FNV-1a hashes of "unused-declaration\napp/lib/a.dart\n
        // Unused function 'foo'\n0" and of the same key ending in "\n1".
        final fingerprints = [
          for (final issue in issues(resultWith([decl(), decl(line: 8)])))
            (issue! as Map<String, Object?>)['fingerprint'],
        ];
        check(
          fingerprints,
        ).deepEquals(['e9950029aa4ba6ac', 'e9950129aa4ba85f']);
      },
    );

    test('puts a finding without a line on the first one', () {
      final [issue as Map<String, Object?>] = issues(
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
