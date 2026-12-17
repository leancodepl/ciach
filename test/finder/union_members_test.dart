/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:ciach/src/finder.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show SymbolKind;
import 'package:test/test.dart';

import '../support/example_package.dart';
import '../support/finder_log.dart';

void main() {
  final fixturePath = examplePath;

  setUpAll(resolveExample);

  group('unused union members (opt-in --also union-members)', () {
    // Scan only the union fixture; cross-file references (the live member
    // constructed in bin/app.dart) still resolve, since the analysis server
    // analyzes the whole package regardless of the candidate filter.
    Future<FinderResult> runUnions({required bool flag}) => Ciach(
      .new(
        rootPath: fixturePath,
        unusedUnionMembers: flag,
        includeGlobs: const ['lib/scenarios/unions.dart'],
      ),
    ).run();

    UnusedDeclaration? findByName(FinderResult result, String name) =>
        result.unused.firstWhereOrNull((decl) => decl.name == name);

    test(
      'flag OFF: the scan settles in its first round, which `-v` does not count',
      () async {
        final lines = finderLog(.FINE);

        await runUnions(flag: false);

        expect(lines, contains(startsWith('Round 1: ')));
        expect(lines, isNot(contains(startsWith('Round 2: '))));
        expect(lines, isNot(contains(startsWith('Settled after'))));
      },
    );

    test(
      'flag ON: a member matched only by a switch-statement case is '
      'reported but report-only (removal blocked, no coupled arms)',
      () async {
        final result = await runUnions(flag: true);
        final decl = findByName(result, 'StatementOnlySignal');
        expect(decl, isNotNull, reason: 'should be flagged dead');
        expect(decl!.kind, SymbolKind.class$);
        // Report-only: the class is surfaced so a human sees it is never
        // constructed, but `--remove` must not delete it or touch its arm.
        expect(decl.removalBlocked, isTrue);
        expect(decl.coupledRemovals, isEmpty);
      },
    );

    test(
      'flag ON: a member matched only by a switch-expression arm is '
      'reported but report-only (removal blocked, no coupled arms)',
      () async {
        final result = await runUnions(flag: true);
        final decl = findByName(result, 'ExpressionOnlySignal');
        expect(decl, isNotNull);
        expect(decl!.removalBlocked, isTrue);
        expect(decl.coupledRemovals, isEmpty);
      },
    );

    test(
      'flag ON: a member matched only by an if-case is reported but report-only (removal blocked, no coupled arms)',
      () async {
        final result = await runUnions(flag: true);
        final decl = findByName(result, 'IfCaseOnlySignal');
        expect(decl, isNotNull, reason: 'still reported as dead');
        expect(decl!.removalBlocked, isTrue);
        // Nothing is coupled: `--also union-members` never removes arms.
        expect(decl.coupledRemovals, isEmpty);
        // The class stays, so its unused getter is reported on its own.
        expect(findByName(result, 'strength')?.removalBlocked, isFalse);
      },
    );

    test(
      'flag ON: a member that is also constructed is never flagged, nor is the sealed supertype',
      () async {
        final names = (await runUnions(
          flag: true,
        )).unused.map((d) => d.qualifiedName).toSet();
        // LiveSignal has a real, non-pattern reference (construction) -> alive.
        expect(names, isNot(contains('LiveSignal')));
        // Signal appears as a parameter/scrutinee type -> a real use.
        expect(names, isNot(contains('Signal')));
      },
    );

    test(
      'flag OFF: every pattern-matched member counts as used (Phase 1 behavior is unchanged)',
      () async {
        final names = (await runUnions(
          flag: false,
        )).unused.map((d) => d.qualifiedName).toSet();
        expect(names, isNot(contains('StatementOnlySignal')));
        expect(names, isNot(contains('ExpressionOnlySignal')));
        expect(names, isNot(contains('IfCaseOnlySignal')));
        expect(names, isNot(contains('LiveSignal')));
        expect(names, isNot(contains('Signal')));
      },
    );
  });
}
