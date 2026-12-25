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
import '../support/copy_tree.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/finder_log.dart';
import '../support/temp_dir.dart';

void main() {
  setUpAll(resolveExample);

  const fixture = ['lib/scenarios/transitive.dart'];

  test('without `transitive`, reports only what nothing references', () async {
    final result = await runFinder(include: fixture, exclude: const []);

    check(result)
      ..unused.qualifiedNames.unorderedEquals([
        '_deadRoot',
        '_secondDeadRoot',
        'Lone',
        'Token.fromJson',
      ])
      ..unused.every(
        .it()..has('onlyReferencedFrom', (d) => d.onlyReferencedFrom).isEmpty,
      )
      ..docOnly.qualifiedNames.deepEquals(['_docLinkedFromDead']);
  });

  test(
    'reports what only dead code references, with the findings that reference it',
    () async {
      final result = await runFinder(
        include: fixture,
        exclude: const [],
        transitive: true,
      );

      const referrers = {
        '_deadRoot': <String>[],
        '_secondDeadRoot': <String>[],
        '_onlyFromDeadRoot': ['_deadRoot'],
        '_deeper': ['_onlyFromDeadRoot'],
        // In source order, not in the order of the server's references.
        '_sharedByDeadRoots': ['_deadRoot', '_secondDeadRoot'],
        '_docLinkedFromDead': ['_deadRoot'],
        // Its members are removed with it, so they aren't reported.
        '_DeadHolder': ['_deadRoot'],
        'Odometer._deadReading': ['_deadRoot'],
        'Odometer._scale': ['Odometer._deadReading'],
        // The members of a dead cycle name each other.
        '_ping': ['_pong'],
        '_pong': ['_ping'],
        '_Chicken': ['_Egg'],
        '_Egg': ['_Chicken'],
        // `--remove` keeps it, so its value and what only it references aren't
        // reported.
        'Lone': <String>[],
        'Token.fromJson': <String>[],
        'Token.new': ['Token.fromJson'],
        // `transitiveAnchor` is live, and it keeps `_usedByLive` and the cycle
        // of `_liveCycle` and `_liveCycleBack`.
      };
      DeadReferrer asReferrer(String name) {
        final finding = findByQualified(result, name)!;
        return (
          qualifiedName: name,
          filePath: finding.filePath,
          line: finding.line,
        );
      }

      check({
        for (final d in result.unused) d.qualifiedName: d.onlyReferencedFrom,
      }).deepEquals({
        for (final MapEntry(key: name, value: names) in referrers.entries)
          name: names.map(asReferrer),
      });
      check(result.docOnly).isEmpty;
      // `Token.new` is the last constructor of a live class with a final field.
      // `Token.fromJson` was found while `Token.new` was still used, so it
      // stays removable.
      check(
        result.unused.where((d) => d.removalBlocked),
      ).qualifiedNames.unorderedEquals(['Lone', 'Token.new']);
    },
  );

  test('stops once a round finds nothing more', () async {
    final messages = finderLog(.FINE);

    // A scan of its own: a result that `runFinder` cached logs nothing.
    await Ciach(.new(rootPath: examplePath, includeGlobs: fixture)).run();

    check(messages)
      ..not(.it()..any(.it()..startsWith('Stopping after')))
      ..contains('Settled after 3 rounds.');
  });

  test(
    'keeps the values of an enum that only a report-only constructor names',
    () async {
      final result = await runFinder(
        include: const ['lib/scenarios/transitive_kept_constructors.dart'],
        exclude: const [],
        transitive: true,
      );

      check({
        for (final d in result.unused)
          (name: d.qualifiedName, blocked: d.removalBlocked),
      }).deepEquals({
        (name: 'KeptConstructor.new', blocked: true),
        (name: 'PlainEnum', blocked: true),
        (name: 'EnhancedEnum', blocked: true),
        (name: 'PartlyUsedEnum.unused', blocked: false),
      });
    },
  );

  test('after `--remove`, a second run has nothing left to remove', () async {
    final copy = createTempDir();
    copyTree(.new(examplePath), copy);
    Future<FinderResult> run() =>
        Ciach(.new(rootPath: copy.path, includeGlobs: fixture)).run();

    final first = await run();
    check(first.unused).qualifiedNames
      ..contains('_ping')
      ..contains('_Chicken');
    removeDeclarations(first.unused, copy.path);

    check(await run())
      ..unused.every(.it()..removalBlocked.isTrue)
      ..docOnly.isEmpty;
  });
}
