/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:ciach/ciach.dart';
import 'package:ciach/src/source/clause_entries.dart';
import 'package:test/test.dart';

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
      expect(prime.removalBlocked, isFalse);
      // `Piston.prime`, and `Turbine.prime` two levels down.
      expect(prime.coupledRemovals, hasLength(2));
      final names = result.unused.map((d) => d.qualifiedName).toSet();
      expect(names, isNot(contains('Piston.prime')));
      expect(names, isNot(contains('Turbine.prime')));
    });

    test('a call to an override keeps the member it overrides', () async {
      // Why an override needs no reference check of its own: the server
      // answers every member of an override family with the same references.
      final names = (await runOverrides()).unused.map((d) => d.qualifiedName);
      expect(names, isNot(contains('Faucet.drip')));
      expect(names, isNot(contains('Tap.drip')));
    });

    test('couples an override that lives in another file', () async {
      final result = await runOverrides();
      final valve = finding(result, 'Valve');
      expect(valve.removalBlocked, isFalse);
      expect(
        overridesOf(valve).single.filePath,
        'lib/scenarios/overrides_impl.dart',
      );
      expect(findByQualified(result, 'Valve.close'), isNull);
    });

    test('keeps a member whose override is in an unscanned file', () async {
      final close = finding(
        await runOverrides(withImplFile: false),
        'Valve.close',
      );
      expect(close.removalBlocked, isTrue);
      expect(close.coupledRemovals, isEmpty);
      expect(close.hint, contains('overridden'));
    });

    test('couples an override declared as a plain field', () async {
      final gauge = finding(await runOverrides(), 'Gauge');
      expect(gauge.removalBlocked, isFalse);
      expect(overridesOf(gauge).single.kind, SymbolKind.field);
    });

    test('keeps a member whose override is a declaring parameter', () async {
      final rating = finding(await runOverrides(), 'Rated.rating');
      expect(rating.removalBlocked, isTrue);
      expect(rating.coupledRemovals, isEmpty);
    });

    test('couples an override sharing a field statement', () async {
      // `final int left = 1, right = 2;`: each variable is coupled as a field,
      // and since both go, the cut is the whole statement.
      final result = await runOverrides();
      final paired = finding(result, 'Paired');
      expect(paired.removalBlocked, isFalse);
      expect(overridesOf(paired).map((r) => r.kind), [
        SymbolKind.field,
        SymbolKind.field,
      ]);
      // Both are overrides, including the one with no annotation of its own.
      final names = result.unused.map((d) => d.qualifiedName).toSet();
      expect(names, isNot(contains('Pair.left')));
      expect(names, isNot(contains('Pair.right')));
    });

    test(
      'couples one declarator and keeps the rest of the statement',
      () async {
        // Only `dead` implements a dead member, so the statement survives.
        final result = await runOverrides();
        final dead = finding(result, 'Halved.dead');
        expect(dead.removalBlocked, isFalse);
        expect(dead.coupledRemovals.single.kind, SymbolKind.field);
        final names = result.unused.map((d) => d.qualifiedName).toSet();
        expect(names, isNot(contains('Halved.live')));
        expect(names, isNot(contains('Mixed.live')));
      },
    );

    test('never reports a member called through the interface', () async {
      final names = (await runOverrides()).unused
          .map((d) => d.qualifiedName)
          .toSet();
      expect(names, isNot(contains('Pump.start')));
      expect(names, isNot(contains('Piston.start')));
    });

    test(
      'keeps the static namesakes that a subclass declares and uses',
      () async {
        final result = await runFinder(
          include: ['lib/scenarios/overrides_static.dart'],
          exclude: const [],
        );
        expect(
          {
            for (final d in result.unused)
              (
                name: d.qualifiedName,
                blocked: d.removalBlocked,
                coupled: d.coupledRemovals.length,
              ),
          },
          {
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
          },
        );
      },
    );

    test('couples the override of a dead method in the default run', () async {
      // `Dog.sound` overrides the dead `Animal.sound`; `--remove` takes both.
      final sound = finding(await runFinder(), 'Animal.sound');
      expect(sound.removalBlocked, isFalse);
      expect(sound.coupledRemovals, hasLength(1));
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
        expect(
          lines,
          containsAll(const [
            '1 dead member is overridden where --remove cannot follow; left in place.',
            'Settled after 2 rounds.',
          ]),
        );
      },
    );
  });
}
