/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  setUpAll(resolveExample);

  // Scan only the union fixture; cross-file references (the live member
  // constructed in bin/app.dart) still resolve, since the analysis server
  // analyzes the whole package regardless of the candidate filter.
  Future<FinderResult> run({required bool unusedUnionMembers}) => runFinder(
    include: const ['lib/scenarios/unions.dart'],
    exclude: const [],
    transitive: true,
    unusedUnionMembers: unusedUnionMembers,
  );

  test(
    'with `--also union-members`, reports the members that only patterns name as report-only',
    () async {
      final result = await run(unusedUnionMembers: true);

      // `LiveSignal` is constructed, and `Signal` is the type of a parameter.
      check(result.unused)
        ..has(
          'names, kinds and removalBlocked',
          (it) =>
              it.map((d) => (d.qualifiedName, d.kind.label, d.removalBlocked)),
        ).deepEquals([
          // Named only by a `case` of a switch statement, by an arm of a
          // switch expression, and by an if-case.
          ('StatementOnlySignal', 'class', true),
          ('ExpressionOnlySignal', 'class', true),
          ('IfCaseOnlySignal', 'class', true),
          // The class stays, so its unused getter is reported on its own.
          ('IfCaseOnlySignal.strength', 'property', false),
        ])
        // `--remove` leaves the arms.
        ..every(.it()..coupledRemovals.isEmpty);
    },
  );

  test('by default, counts a pattern as a use of the member', () async {
    final result = await run(unusedUnionMembers: false);

    check(
      result.unused,
    ).qualifiedNames.deepEquals(['IfCaseOnlySignal.strength']);
  });
}
