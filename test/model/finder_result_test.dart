/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../support/findings.dart';

void main() {
  group('hasFindings', () {
    test('is true with an unused declaration', () {
      check(resultWith([decl()]).hasFindings).isTrue;
    });

    test('is true with an empty file', () {
      check(
        resultWith(const [], emptyFiles: ['lib/blank.dart']).hasFindings,
      ).isTrue;
    });

    test(
      'is false with an empty conditional-import variant, which `--remove` leaves',
      () {
        check(
          resultWith(const [], emptyVariants: ['lib/web.dart']).hasFindings,
        ).isFalse;
      },
    );

    test('is false with nothing found', () {
      check(resultWith(const []).hasFindings).isFalse;
    });
  });
}
