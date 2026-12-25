/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/src/finder.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/remove/remover.dart';
import 'package:collection/collection.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/copy_tree.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/finder_log.dart';
import '../support/temp_dir.dart';

void main() {
  final fixturePath = examplePath;

  setUpAll(resolveExample);

  group('transitive', () {
    const fixture = ['lib/scenarios/transitive.dart'];

    Future<FinderResult> runTransitive({bool transitive = true}) =>
        runFinder(include: fixture, exclude: const [], transitive: transitive);

    Set<String> names(Iterable<UnusedDeclaration> decls) =>
        decls.map((d) => d.qualifiedName).toSet();

    DeadReferrer asOwner(FinderResult result, String qualified) {
      final decl = findByQualified(result, qualified)!;
      return (
        qualifiedName: decl.qualifiedName,
        filePath: decl.filePath,
        line: decl.line,
      );
    }

    test('flag OFF: only what nothing references is reported', () async {
      final result = await runTransitive(transitive: false);
      check(
        names(result.unused),
      ).deepEquals({'_deadRoot', '_secondDeadRoot', 'Lone', 'Token.fromJson'});
      check(names(result.docOnly)).deepEquals({'_docLinkedFromDead'});
      check(
        result.unused.map((d) => d.onlyReferencedFrom),
      ).every(.it()..isEmpty);
    });

    test('flag ON: what only dead code referenced is reported too, each '
        'naming the finding it hangs on, and so are dead cycles', () async {
      final result = await runTransitive();
      check(names(result.unused)).deepEquals({
        '_ping',
        '_pong',
        '_Chicken',
        '_Egg',
        '_deadRoot',
        '_secondDeadRoot',
        'Lone',
        '_onlyFromDeadRoot',
        '_deeper',
        '_sharedByDeadRoots',
        '_docLinkedFromDead',
        '_DeadHolder',
        'Odometer._deadReading',
        'Odometer._scale',
        'Token.fromJson',
        'Token.new',
      });
      check(names(result.docOnly)).isEmpty;

      List<DeadReferrer> via(String name) =>
          findByQualified(result, name)!.onlyReferencedFrom;
      check(via('_deadRoot'), because: 'dead in its own right').isEmpty;
      check(via('Lone')).isEmpty;
      check(
        via('_onlyFromDeadRoot'),
      ).deepEquals([asOwner(result, '_deadRoot')]);
      check(via('_deeper')).deepEquals([asOwner(result, '_onlyFromDeadRoot')]);
      check(
        via('_docLinkedFromDead'),
      ).deepEquals([asOwner(result, '_deadRoot')]);
      check(via('_DeadHolder')).deepEquals([asOwner(result, '_deadRoot')]);
      check(
        via('Odometer._deadReading'),
      ).deepEquals([asOwner(result, '_deadRoot')]);
      check(
        via('Odometer._scale'),
      ).deepEquals([asOwner(result, 'Odometer._deadReading')]);
      // Referenced from two dead declarations: both are named, in source
      // order, not just whichever reference the server reported first.
      check(via('_sharedByDeadRoots')).deepEquals([
        asOwner(result, '_deadRoot'),
        asOwner(result, '_secondDeadRoot'),
      ]);
    });

    test(
      'flag ON: a finding a group guard would block later stays removable, and the rounds settle',
      () async {
        final messages = finderLog(.FINE);
        // A scan of its own: a result that `runFinder` cached logs nothing.
        final result = await Ciach(
          .new(rootPath: fixturePath, includeGlobs: fixture),
        ).run();
        check(messages)
          ..not(.it()..any(.it()..startsWith('Stopping after')))
          ..contains('Settled after 3 rounds.');
        // Removable in round one, while `Token.new` was still used.
        check(
          findByQualified(result, 'Token.fromJson')!.removalBlocked,
        ).isFalse;
        // Dead once `fromJson` is, but the last constructor of a live class with
        // a final field, so it stays.
        final ctor = findByQualified(result, 'Token.new')!;
        check(ctor)
          ..removalBlocked.isTrue
          ..has(
            'onlyReferencedFrom',
            (u) => u.onlyReferencedFrom,
          ).deepEquals([asOwner(result, 'Token.fromJson')]);
      },
    );

    test("flag ON: a dead class's members go with it, unreported", () async {
      final result = await runTransitive();
      final holder = findByQualified(result, '_DeadHolder');
      check(holder).isNotNull()
        ..kind.equals(.class$)
        ..removalBlocked.isFalse;
      for (final member in ['_', 'make', 'value', '_seed']) {
        check(
          findByQualified(result, '_DeadHolder.$member'),
          because: '$member is removed with the class',
        ).isNull;
      }
    });

    test(
      'flag ON: a report-only finding stays, and keeps what it alone references',
      () async {
        final result = await runTransitive();
        final lone = findByQualified(result, 'Lone');
        check(
          lone,
          because: 'its only value is unused',
        ).isNotNull().removalBlocked.isTrue;
        check(findByQualified(result, 'Lone.only')).isNull;
        check(findByQualified(result, '_loneArg')).isNull;
      },
    );

    test(
      'flag ON: an enum that only a report-only constructor names keeps its values',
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

    test('flag ON: each member of a dead cycle names the others', () async {
      final result = await runTransitive();
      List<DeadReferrer> via(String name) =>
          findByQualified(result, name)!.onlyReferencedFrom;
      check(via('_ping')).deepEquals([asOwner(result, '_pong')]);
      check(via('_pong')).deepEquals([asOwner(result, '_ping')]);
      check(via('_Chicken')).deepEquals([asOwner(result, '_Egg')]);
      check(via('_Egg')).deepEquals([asOwner(result, '_Chicken')]);
      check(findByQualified(result, '_Chicken.lay')).isNull;
      check(findByQualified(result, '_Egg.hatch')).isNull;
    });

    test(
      'flag ON: a live anchor keeps its chain, and a cycle it enters',
      () async {
        final result = await runTransitive();
        for (final name in [
          'transitiveAnchor',
          '_usedByLive',
          '_liveCycle',
          '_liveCycleBack',
        ]) {
          check(findByQualified(result, name), because: name).isNull;
        }
      },
    );

    test(
      'flag ON: after --remove, a second run has nothing left to remove',
      () async {
        final copy = createTempDir();
        copyTree(.new(fixturePath), copy);
        Future<FinderResult> run() =>
            Ciach(.new(rootPath: copy.path, includeGlobs: fixture)).run();

        final first = await run();
        check(names(first.unused))
          ..contains('_ping')
          ..contains('_Chicken');
        removeDeclarations(first.unused, copy.path);

        final second = await run();
        check(names(second.unused.whereNot((d) => d.removalBlocked))).isEmpty;
        check(names(second.docOnly)).isEmpty;
      },
    );
  });
}
