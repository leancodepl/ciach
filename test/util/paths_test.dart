/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/util/paths.dart';
import 'package:test/test.dart';

void main() {
  test('`escapeGlob` escapes each glob metacharacter with a backslash', () {
    expect(escapeGlob(r'a*b?[c]{d,e}\f.dart'), r'a\*b\?\[c\]\{d\,e\}\\f.dart');
  });

  group('relativeUsagePosix', () {
    test('gives a path inside the scanned package relative to it', () {
      expect(
        relativeUsagePosix(
          '/repo/pkgs/app/lib/x.dart',
          '/repo/pkgs/app',
          '/repo',
        ),
        'lib/x.dart',
      );
    });

    test(
      'gives a path outside the scanned package relative to the analysis root',
      () {
        expect(
          relativeUsagePosix(
            '/repo/pkgs/other/lib/x.dart',
            '/repo/pkgs/app',
            '/repo',
          ),
          'pkgs/other/lib/x.dart',
        );
      },
    );
  });
}
