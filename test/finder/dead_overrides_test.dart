/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/clause_entries.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/finder_log.dart';

void main() {
  setUpAll(resolveExample);

  // bin/app.dart keeps the types of the fixture alive.
  const fixture = [
    'lib/scenarios/overrides.dart',
    'lib/scenarios/overrides_impl.dart',
  ];

  test(
    'couples every override of a dead member to its removal, and keeps a member with an override that cannot go',
    () async {
      final result = await runFinder(include: fixture, exclude: const []);

      final [file, otherFile] = fixture;
      check(result.unused)
        ..has(
          'overrides',
          (ds) => {
            for (final d in ds)
              d.qualifiedName: [
                for (final removal in d.coupledRemovals)
                  if (removal.kind != clauseCutKind)
                    (removal.kind, removal.filePath),
              ],
          },
        ).deepEquals({
          // `Piston.prime`, and `Turbine.prime` two levels down.
          'Pump.prime': [(SymbolKind.method, file), (SymbolKind.method, file)],
          // Only `implements` clauses use `Gauge`, `Paired` and `Valve`, so
          // each goes as a whole, with the overrides of its dead members.
          'Gauge': [(SymbolKind.field, file)],
          // A declaring parameter overrides it.
          'Rated.rating': [],
          // Both variables of one statement.
          'Paired': [(SymbolKind.field, file), (SymbolKind.field, file)],
          // One variable of a statement whose other variable stays.
          'Halved.dead': [(SymbolKind.field, file)],
          'Valve': [(SymbolKind.method, otherFile)],
        })
        ..has(
          'blocked',
          (ds) => ds.where((d) => d.removalBlocked),
        ).qualifiedNames.deepEquals(['Rated.rating']);
    },
  );

  test('keeps a member whose override is in an unscanned file', () async {
    final result = await runFinder(include: [fixture.first], exclude: const []);
    check(findByQualified(result, 'Valve.close')).isNotNull()
      ..removalBlocked.isTrue
      ..coupledRemovals.isEmpty
      ..hint.equals(Verdict.overriddenHint);
  });

  test(
    'keeps the static namesakes that a subclass declares and uses',
    () async {
      final result = await runFinder(
        include: const ['lib/scenarios/overrides_static.dart'],
        exclude: const [],
      );
      check(result.unused)
        ..qualifiedNames.unorderedEquals([
          'StaticBase.field',
          'StaticBase.constant',
          'StaticBase.method',
          'StaticBase.getter',
          'StaticBase.setter',
          'StaticSubclass.unusedInBoth',
          'StaticBase.unusedInBoth',
        ])
        ..every(
          .it()
            ..removalBlocked.isFalse
            ..coupledRemovals.isEmpty,
        );
    },
  );

  test('couples the override of a dead method in the default run', () async {
    // `Dog.sound` overrides the dead `Animal.sound`; `--remove` takes both.
    check(findByQualified(await runFinder(), 'Animal.sound')).isNotNull()
      ..removalBlocked.isFalse
      ..coupledRemovals.length.equals(1);
  });

  test(
    '`-v` counts the dead members that `--remove` cannot follow into an override, and the rounds',
    () async {
      final lines = finderLog(.FINE);

      // A scan of its own: a result that `runFinder` cached logs nothing.
      await Ciach(.new(rootPath: examplePath, includeGlobs: fixture)).run();

      // `Rated.rating` is the blocked member.
      check(lines)
        ..contains(
          '1 dead member is overridden where --remove cannot follow; left in place.',
        )
        ..contains('Settled after 2 rounds.');
    },
  );
}
