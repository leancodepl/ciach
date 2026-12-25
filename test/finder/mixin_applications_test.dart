/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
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

      check(result.unused)
        ..qualifiedNames.unorderedEquals({
          'SuperCallBase.uncalled',
          'NamedCallBase.new',
          'UncalledBase.new',
          'UncalledMixinApplication',
          'UncalledSubclass.new',
        })
        // Its superclass needs an argument.
        ..has(
          'blocked',
          (ds) => ds.where((d) => d.removalBlocked),
        ).qualifiedNames.deepEquals(['UncalledSubclass.new']);
    },
  );
}
