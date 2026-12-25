/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:test/test.dart';

import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  setUpAll(resolveExample);

  test(
    'a constructor is used when code calls it through a mixin application class of its class',
    () async {
      final result = await runFinder(
        include: const ['lib/scenarios/mixin_applications*.dart'],
        exclude: const [],
      );

      expect(result.unused.map((d) => d.qualifiedName), {
        'SuperCallBase.uncalled',
        'NamedCallBase.new',
        'UncalledBase.new',
        'UncalledMixinApplication',
        'UncalledSubclass.new',
      });
      expect(
        result.unused
            .where((d) => d.removalBlocked)
            .map((d) => d.qualifiedName),
        ['UncalledSubclass.new'],
        reason: 'the superclass needs an argument',
      );
    },
  );
}
