/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:collection/collection.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  setUpAll(resolveExample);

  group('unused union members (opt-in --also union-members)', () {
    // Scan only the union fixture; cross-file references (the live member
    // constructed in bin/app.dart) still resolve, since the analysis server
    // analyzes the whole package regardless of the candidate filter.
    Future<FinderResult> runUnions({required bool flag}) => runFinder(
      include: const ['lib/scenarios/unions.dart'],
      exclude: const [],
      transitive: true,
      unusedUnionMembers: flag,
    );

    UnusedDeclaration? findByName(FinderResult result, String name) =>
        result.unused.firstWhereOrNull((decl) => decl.name == name);

    test(
      'flag ON: a member matched only by a switch-statement case is '
      'reported but report-only (removal blocked, no coupled arms)',
      () async {
        final result = await runUnions(flag: true);
        final decl = findByName(result, 'StatementOnlySignal');
        check(decl, because: 'should be flagged dead').isNotNull();
        check(decl!.kind).equals(.class$);
        // Report-only: the class is surfaced so a human sees it is never
        // constructed, but `--remove` must not delete it or touch its arm.
        check(decl.removalBlocked).isTrue;
        check(decl.coupledRemovals).isEmpty;
      },
    );

    test(
      'flag ON: a member matched only by a switch-expression arm is '
      'reported but report-only (removal blocked, no coupled arms)',
      () async {
        final result = await runUnions(flag: true);
        final decl = findByName(result, 'ExpressionOnlySignal');
        check(decl).isNotNull();
        check(decl!.removalBlocked).isTrue;
        check(decl.coupledRemovals).isEmpty;
      },
    );

    test(
      'flag ON: a member matched only by an if-case is reported but report-only (removal blocked, no coupled arms)',
      () async {
        final result = await runUnions(flag: true);
        final decl = findByName(result, 'IfCaseOnlySignal');
        check(decl, because: 'still reported as dead').isNotNull();
        check(decl!.removalBlocked).isTrue;
        // Nothing is coupled: `--also union-members` never removes arms.
        check(decl.coupledRemovals).isEmpty;
        // The class stays, so its unused getter is reported on its own.
        check(findByName(result, 'strength')?.removalBlocked).equals(false);
      },
    );

    test(
      'flag ON: a member that is also constructed is never flagged, nor is the sealed supertype',
      () async {
        final names = (await runUnions(
          flag: true,
        )).unused.map((d) => d.qualifiedName).toSet();
        // LiveSignal has a real, non-pattern reference (construction) -> alive.
        check(names).doesNotContain('LiveSignal');
        // Signal appears as a parameter/scrutinee type -> a real use.
        check(names).doesNotContain('Signal');
      },
    );

    test(
      'flag OFF: every pattern-matched member counts as used (Phase 1 behavior is unchanged)',
      () async {
        final names = (await runUnions(
          flag: false,
        )).unused.map((d) => d.qualifiedName).toSet();
        check(names)
          ..doesNotContain('StatementOnlySignal')
          ..doesNotContain('ExpressionOnlySignal')
          ..doesNotContain('IfCaseOnlySignal')
          ..doesNotContain('LiveSignal')
          ..doesNotContain('Signal');
      },
    );
  });
}
