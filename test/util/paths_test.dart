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

  test(
    '`relativeUsagePosix` starts at the scanned package, or at the analysis root for a path outside the package',
    () {
      const expected = {
        '/repo/pkgs/app/lib/x.dart': 'lib/x.dart',
        '/repo/pkgs/other/lib/x.dart': 'pkgs/other/lib/x.dart',
      };
      check({
        for (final path in expected.keys)
          path: relativeUsagePosix(path, '/repo/pkgs/app', '/repo'),
      }).deepEquals(expected);
    },
  );

  test('`splitExtensions` splits a path at the first dot of its file name', () {
    const expected = {
      'lib/strings.dart': (stem: 'lib/strings', extensions: '.dart'),
      'lib/strings.gen.dart': (stem: 'lib/strings', extensions: '.gen.dart'),
      'lib.v2/strings.dart': (stem: 'lib.v2/strings', extensions: '.dart'),
      'lib.v2/LICENSE': (stem: 'lib.v2/LICENSE', extensions: ''),
    };
    check({
      for (final path in expected.keys) path: splitExtensions(path),
    }).deepEquals(expected);
  });
}
