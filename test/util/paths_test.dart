/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('`escapeGlob` escapes each glob metacharacter with a backslash', () {
    check(
      escapeGlob(r'a*b?[c]{d,e}\f.dart'),
    ).equals(r'a\*b\?\[c\]\{d\,e\}\\f.dart');
  });

  group('relativeUsagePosix', () {
    test('gives a path inside the scanned package relative to it', () {
      check(
        relativeUsagePosix(
          '/repo/pkgs/app/lib/x.dart',
          '/repo/pkgs/app',
          '/repo',
        ),
      ).equals('lib/x.dart');
    });

    test(
      'gives a path outside the scanned package relative to the analysis root',
      () {
        check(
          relativeUsagePosix(
            '/repo/pkgs/other/lib/x.dart',
            '/repo/pkgs/app',
            '/repo',
          ),
        ).equals('pkgs/other/lib/x.dart');
      },
    );
  });
}
