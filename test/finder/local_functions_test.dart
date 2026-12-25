/*
 * AI-Provenance:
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

  const fixture = ['lib/scenarios/local_functions.dart'];

  for (final transitive in const [false, true]) {
    test(
      'an unused local function does not make the type that contains it look unused or left empty, with `transitive: $transitive`',
      () async {
        final result = await runFinder(
          include: fixture,
          exclude: const [],
          transitive: transitive,
        );
        check(result)
          ..unused.qualifiedNames.deepEquals([
            'Labeled.unusedInLabel',
            'Labeled.stale',
            'unusedInInitials',
            'Untouched',
            'Sailing.unusedInSail',
            'Rowing.unusedInRow',
            'Drifting',
            'Side.unusedInIsPort',
            'Knots.unusedInDoubled',
          ])
          ..emptiedContainers.isEmpty;
      },
    );
  }
}
