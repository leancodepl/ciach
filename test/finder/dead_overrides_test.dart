/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/source/clause_entries.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/finder_log.dart';

void main() {
  setUpAll(resolveExample);

  group('dead members with overrides', () {
    // The fixture's types are kept alive from bin/app.dart.
    Future<FinderResult> runOverrides({bool withImplFile = true}) => runFinder(
      include: [
        'lib/scenarios/overrides.dart',
        if (withImplFile) 'lib/scenarios/overrides_impl.dart',
      ],
      exclude: const [],
    );

    UnusedDeclaration finding(FinderResult result, String name) =>
        result.unused.firstWhere((d) => d.qualifiedName == name);

    // A type that only `implements` clauses use is reported instead of its
    // dead members, and its finding carries their overrides.
    List<CoupledRemoval> overridesOf(UnusedDeclaration type) => type
        .coupledRemovals
        .where((removal) => removal.kind != clauseCutKind)
        .toList();

    test('couples every override of a dead member to its removal', () async {
      final result = await runOverrides();
      final prime = finding(result, 'Pump.prime');
      check(prime)
        ..removalBlocked.isFalse
        // `Piston.prime`, and `Turbine.prime` two levels down.
        ..coupledRemovals.length.equals(2);
      final names = result.unused.map((d) => d.qualifiedName).toSet();
      check(names)
        ..doesNotContain('Piston.prime')
        ..doesNotContain('Turbine.prime');
    });

    test('a call to an override keeps the member it overrides', () async {
      // Why an override needs no reference check of its own: the server
      // answers every member of an override family with the same references.
      final names = (await runOverrides()).unused.map((d) => d.qualifiedName);
      check(names)
        ..doesNotContain('Faucet.drip')
        ..doesNotContain('Tap.drip');
    });

    test('couples an override that lives in another file', () async {
      final result = await runOverrides();
      final valve = finding(result, 'Valve');
      check(valve.removalBlocked).isFalse;
      check(
        overridesOf(valve).single.filePath,
      ).equals('lib/scenarios/overrides_impl.dart');
      check(findByQualified(result, 'Valve.close')).isNull;
    });

    test('keeps a member whose override is in an unscanned file', () async {
      final close = finding(
        await runOverrides(withImplFile: false),
        'Valve.close',
      );
      check(close)
        ..removalBlocked.isTrue
        ..coupledRemovals.isEmpty
        ..hint.isNotNull().contains('overridden');
    });

    test('couples an override declared as a plain field', () async {
      final gauge = finding(await runOverrides(), 'Gauge');
      check(gauge.removalBlocked).isFalse;
      check(overridesOf(gauge).single.kind).equals(.field);
    });

    test('keeps a member whose override is a declaring parameter', () async {
      final rating = finding(await runOverrides(), 'Rated.rating');
      check(rating)
        ..removalBlocked.isTrue
        ..coupledRemovals.isEmpty;
    });

    test('couples an override sharing a field statement', () async {
      // `final int left = 1, right = 2;`: each variable is coupled as a field,
      // and since both go, the cut is the whole statement.
      final result = await runOverrides();
      final paired = finding(result, 'Paired');
      check(paired.removalBlocked).isFalse;
      check(
        overridesOf(paired).map((r) => r.kind),
      ).deepEquals([SymbolKind.field, SymbolKind.field]);
      // Both are overrides, including the one with no annotation of its own.
      final names = result.unused.map((d) => d.qualifiedName).toSet();
      check(names)
        ..doesNotContain('Pair.left')
        ..doesNotContain('Pair.right');
    });

    test(
      'couples one declarator and keeps the rest of the statement',
      () async {
        // Only `dead` implements a dead member, so the statement survives.
        final result = await runOverrides();
        final dead = finding(result, 'Halved.dead');
        check(dead)
          ..removalBlocked.isFalse
          ..coupledRemovals.single.has('kind', (it) => it.kind).equals(.field);
        final names = result.unused.map((d) => d.qualifiedName).toSet();
        check(names)
          ..doesNotContain('Halved.live')
          ..doesNotContain('Mixed.live');
      },
    );

    test('never reports a member called through the interface', () async {
      final names = (await runOverrides()).unused
          .map((d) => d.qualifiedName)
          .toSet();
      check(names)
        ..doesNotContain('Pump.start')
        ..doesNotContain('Piston.start');
    });

    test(
      'keeps the static namesakes that a subclass declares and uses',
      () async {
        final result = await runFinder(
          include: ['lib/scenarios/overrides_static.dart'],
          exclude: const [],
        );
        check({
          for (final d in result.unused)
            (
              name: d.qualifiedName,
              blocked: d.removalBlocked,
              coupled: d.coupledRemovals.length,
            ),
        }).deepEquals({
          for (final name in const [
            'StaticBase.field',
            'StaticBase.constant',
            'StaticBase.method',
            'StaticBase.getter',
            'StaticBase.setter',
            'StaticSubclass.unusedInBoth',
            'StaticBase.unusedInBoth',
          ])
            (name: name, blocked: false, coupled: 0),
        });
      },
    );

    test('couples the override of a dead method in the default run', () async {
      // `Dog.sound` overrides the dead `Animal.sound`; `--remove` takes both.
      final sound = finding(await runFinder(), 'Animal.sound');
      check(sound)
        ..removalBlocked.isFalse
        ..coupledRemovals.length.equals(1);
    });

    test(
      '`-v` counts the dead members that `--remove` cannot follow into an override, and the rounds',
      () async {
        final lines = finderLog(.FINE);

        await Ciach(
          .new(
            rootPath: examplePath,
            includeGlobs: const [
              'lib/scenarios/overrides.dart',
              'lib/scenarios/overrides_impl.dart',
            ],
          ),
        ).run();

        // `Rated.rating` is the blocked member.
        check(lines)
          ..contains(
            '1 dead member is overridden where --remove cannot follow; left in place.',
          )
          ..contains('Settled after 2 rounds.');
      },
    );
  });
}
