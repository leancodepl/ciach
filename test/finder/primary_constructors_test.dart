/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  setUpAll(resolveExample);

  group('primary constructors (Dart 3.13)', () {
    Future<FinderResult> runPrimary() => runFinder(
      include: ['lib/scenarios/primary_constructors.dart'],
      exclude: const [],
    );

    test("reports exactly the fixture's dead declarations", () async {
      final result = await runPrimary();
      check(result.unused.map((d) => d.qualifiedName).toSet()).deepEquals({
        'Suit.spades',
        'DeadPoint',
        'Registry.deadNamed',
        'Registry.deadFactory',
        'Registry.deadRedirect',
        'Registry.deadCounter',
        // Declaring parameters: positional, named, optional positional.
        'Endpoint.port',
        'Chip.badge',
        'Ranged.high',
        'Secret.seed',
        // The fixture's own entry points, called by nothing in the scan.
        'usePrimaryConstructors',
        'useSecretType',
      });
    });

    test("a primary constructor's body part is never a finding of its own", () {
      // The server reports `this : assert(…);` as a constructor named `this`.
      return check(
        runPrimary().then((r) => r.unused.map((d) => d.qualifiedName)),
      ).completes(
        .it()
          ..doesNotContain('Delta.this')
          ..doesNotContain('Delta.new'),
      );
    });

    test(
      'a dead declaring parameter is reported but removal-blocked',
      () async {
        final result = await runPrimary();
        // A parameter group's own brackets must not be taken for the body.
        for (final qualified in const [
          'Endpoint.port',
          'Chip.badge',
          'Ranged.high',
        ]) {
          final decl = findByQualified(result, qualified);
          check(decl, because: 'nothing ever reads $qualified').isNotNull();
          check(decl!.kind).equals(.field);
          check(decl.removalBlocked).isTrue;
          check(decl.hint).isNotNull().contains('declaring parameter');
        }
      },
    );

    test('a dead class takes its header declarations with it', () async {
      final result = await runPrimary();
      final decl = findByQualified(result, 'DeadPoint');
      check(decl).isNotNull();
      check(decl!.kind).equals(.class$);
      check(decl.removalBlocked).isFalse;
      for (final qualified in const ['DeadPoint.x', 'DeadPoint.y']) {
        check(findByQualified(result, qualified)).isNull;
      }
    });

    test('abbreviated `new`/`factory` constructors stay removable', () async {
      final result = await runPrimary();
      for (final qualified in const [
        'Registry.deadNamed',
        'Registry.deadFactory',
        'Registry.deadRedirect',
      ]) {
        final decl = findByQualified(result, qualified);
        check(decl, because: '$qualified is never invoked').isNotNull();
        check(decl!.kind).equals(.constructor);
        check(
          decl.removalBlocked,
          because: '$qualified is a body member',
        ).isFalse;
      }
    });

    test('a primary constructor asked for on its own is report-only', () async {
      // Without class candidates to absorb it, a dead class's header
      // constructor is reported on its own.
      final result = await runFinder(
        include: ['lib/scenarios/primary_constructors.dart'],
        exclude: const [],
        kinds: const {.constructor},
      );
      final decl = findByQualified(result, 'DeadPoint.new');
      check(decl, because: '`DeadPoint` is never constructed').isNotNull();
      check(decl!.removalBlocked).isTrue;
      check(decl.hint).isNotNull().contains('primary constructor');
      check(findByQualified(result, 'Point.new')).isNull;
      // A query at the header resolves to the class, so `Secret._` inherits the
      // references of a class that is still used as a type.
      check(findByQualified(result, 'Secret._')).isNull;
    });
  });
}
