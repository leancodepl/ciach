/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:pro_lsp/pro_lsp.dart' show SymbolKind;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  setUpAll(resolveExample);

  test(
    "reports exactly the fixture's dead declarations, and the declaring parameters as report-only",
    () async {
      const declaringParameter =
          'declaring parameter of the primary constructor — removing it '
          'changes the constructor signature at every call site';
      final result = await runFinder(
        include: ['lib/scenarios/primary_constructors.dart'],
        exclude: const [],
      );

      // The server reports the body part `this : assert(…);` of `Delta` as a
      // constructor named `this`, which is never a finding.
      check([
        for (final d in result.unused)
          (d.qualifiedName, d.kind, d.removalBlocked, d.hint),
      ]).deepEquals([
        ('Suit.spades', SymbolKind.enumMember, false, null),
        // Reported without the declarations in its header.
        ('DeadPoint', SymbolKind.class$, false, null),
        // Abbreviated `new` and `factory` constructors.
        ('Registry.deadNamed', SymbolKind.constructor, false, null),
        ('Registry.deadFactory', SymbolKind.constructor, false, null),
        ('Registry.deadRedirect', SymbolKind.constructor, false, null),
        ('Registry.deadCounter', SymbolKind.field, false, null),
        // Declaring parameters: positional, named, optional positional. The
        // brackets of a parameter group must not be taken for the body.
        ('Endpoint.port', SymbolKind.field, true, declaringParameter),
        ('Chip.badge', SymbolKind.field, true, declaringParameter),
        ('Ranged.high', SymbolKind.field, true, declaringParameter),
        ('Secret.seed', SymbolKind.field, true, declaringParameter),
        // The fixture's own entry points, called by nothing in the scan.
        ('usePrimaryConstructors', SymbolKind.function, false, null),
        ('useSecretType', SymbolKind.function, false, null),
      ]);
    },
  );

  test('a primary constructor asked for on its own is report-only', () async {
    // Without class candidates to absorb it, a dead class's header constructor
    // is reported on its own.
    final result = await runFinder(
      include: ['lib/scenarios/primary_constructors.dart'],
      exclude: const [],
      kinds: const {.constructor},
    );

    check(findByQualified(result, 'DeadPoint.new')).isNotNull()
      ..removalBlocked.isTrue
      ..hint.isNotNull().contains('primary constructor');
    check(result.unused).qualifiedNames
      ..doesNotContain('Point.new')
      // A query at the header resolves to the class, so `Secret._` inherits the
      // references of a class that is still used as a type.
      ..doesNotContain('Secret._');
  });
}
