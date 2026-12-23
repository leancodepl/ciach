/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:test/test.dart';

import '../support/findings.dart';

void main() {
  group('hasFindings', () {
    test('is true with an unused declaration', () {
      expect(resultWith([decl()]).hasFindings, isTrue);
    });

    test('is true with an empty file', () {
      expect(
        resultWith(const [], emptyFiles: ['lib/blank.dart']).hasFindings,
        isTrue,
      );
    });

    test(
      'is false with an empty conditional-import variant, which `--remove` leaves',
      () {
        expect(
          resultWith(const [], emptyVariants: ['lib/web.dart']).hasFindings,
          isFalse,
        );
      },
    );

    test('is false with nothing found', () {
      expect(resultWith(const []).hasFindings, isFalse);
    });
  });
}
