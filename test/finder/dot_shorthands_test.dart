/*
 * AI-Provenance:
 *   model: claude-opus-5-5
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
  test(
    'reports only the declarations that no dot shorthand reaches, in any context that allows a shorthand',
    () async {
      await resolveExample();

      final result = await runFinder(
        include: const [
          'lib/scenarios/dot_shorthands.dart',
          'lib/scenarios/dot_shorthand_uses.dart',
        ],
        exclude: const [],
      );

      check(result)
        ..unused.qualifiedNames.unorderedEquals({
          'Weight.deadWeight',
          'Tier.deadStandard',
          'Palette.deadCtor',
          'Palette.deadGetter',
          'Palette.deadParse',
          'Box.deadFilled',
          // A shorthand for one constructor of a class does not keep the
          // others.
          'Tint.deadTint',
          'DeadLayer.new',
          // Only the constructor above sets it.
          'DeadLayer.depth',
          // Its default value is a shorthand, and no call passes it.
          '_defaulted.weight',
          // Nothing calls the function with the shorthands.
          'exerciseDotShorthands',
        })
        // A doc comment must not hide a shorthand that the search misses.
        ..docOnly.isEmpty;
    },
  );
}
