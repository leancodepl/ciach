/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:ciach/src/finder.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/remove/remover.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show SymbolKind;
import 'package:test/test.dart';

import '../support/copy_tree.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/finder_log.dart';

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
      expect(names(result.unused), {
        '_deadRoot',
        '_secondDeadRoot',
        'Lone',
        'Token.fromJson',
      });
      expect(names(result.docOnly), {'_docLinkedFromDead'});
      expect(
        result.unused.map((d) => d.onlyReferencedFrom),
        everyElement(isEmpty),
      );
    });

    test('flag ON: what only dead code referenced is reported too, each '
        'naming the finding it hangs on, and so are dead cycles', () async {
      final result = await runTransitive();
      expect(names(result.unused), {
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
      expect(names(result.docOnly), isEmpty);

      List<DeadReferrer> via(String name) =>
          findByQualified(result, name)!.onlyReferencedFrom;
      expect(via('_deadRoot'), isEmpty, reason: 'dead in its own right');
      expect(via('Lone'), isEmpty);
      expect(via('_onlyFromDeadRoot'), [asOwner(result, '_deadRoot')]);
      expect(via('_deeper'), [asOwner(result, '_onlyFromDeadRoot')]);
      expect(via('_docLinkedFromDead'), [asOwner(result, '_deadRoot')]);
      expect(via('_DeadHolder'), [asOwner(result, '_deadRoot')]);
      expect(via('Odometer._deadReading'), [asOwner(result, '_deadRoot')]);
      expect(via('Odometer._scale'), [
        asOwner(result, 'Odometer._deadReading'),
      ]);
      // Referenced from two dead declarations: both are named, in source
      // order, not just whichever reference the server reported first.
      expect(via('_sharedByDeadRoots'), [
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
        expect(messages, isNot(contains(startsWith('Stopping after'))));
        expect(messages, contains('Settled after 3 rounds.'));
        // Removable in round one, while `Token.new` was still used.
        expect(
          findByQualified(result, 'Token.fromJson')!.removalBlocked,
          isFalse,
        );
        // Dead once `fromJson` is, but the last constructor of a live class with
        // a final field, so it stays.
        final ctor = findByQualified(result, 'Token.new')!;
        expect(ctor.removalBlocked, isTrue);
        expect(ctor.onlyReferencedFrom, [asOwner(result, 'Token.fromJson')]);
      },
    );

    test("flag ON: a dead class's members go with it, unreported", () async {
      final result = await runTransitive();
      final holder = findByQualified(result, '_DeadHolder');
      expect(holder, isNotNull);
      expect(holder!.kind, SymbolKind.class$);
      expect(holder.removalBlocked, isFalse);
      for (final member in ['_', 'make', 'value', '_seed']) {
        expect(
          findByQualified(result, '_DeadHolder.$member'),
          isNull,
          reason: '$member is removed with the class',
        );
      }
    });

    test(
      'flag ON: a report-only finding stays, and keeps what it alone references',
      () async {
        final result = await runTransitive();
        final lone = findByQualified(result, 'Lone');
        expect(lone, isNotNull);
        expect(
          lone!.removalBlocked,
          isTrue,
          reason: 'its only value is unused',
        );
        expect(findByQualified(result, 'Lone.only'), isNull);
        expect(findByQualified(result, '_loneArg'), isNull);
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
        expect(
          {
            for (final d in result.unused)
              (name: d.qualifiedName, blocked: d.removalBlocked),
          },
          {
            (name: 'KeptConstructor.new', blocked: true),
            (name: 'PlainEnum', blocked: true),
            (name: 'EnhancedEnum', blocked: true),
            (name: 'PartlyUsedEnum.unused', blocked: false),
          },
        );
      },
    );

    test('flag ON: each member of a dead cycle names the others', () async {
      final result = await runTransitive();
      List<DeadReferrer> via(String name) =>
          findByQualified(result, name)!.onlyReferencedFrom;
      expect(via('_ping'), [asOwner(result, '_pong')]);
      expect(via('_pong'), [asOwner(result, '_ping')]);
      expect(via('_Chicken'), [asOwner(result, '_Egg')]);
      expect(via('_Egg'), [asOwner(result, '_Chicken')]);
      expect(findByQualified(result, '_Chicken.lay'), isNull);
      expect(findByQualified(result, '_Egg.hatch'), isNull);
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
          expect(findByQualified(result, name), isNull, reason: name);
        }
      },
    );

    test(
      'flag ON: after --remove, a second run has nothing left to remove',
      () async {
        final copy = Directory.systemTemp.createTempSync('ciach_transitive_');
        addTearDown(() => copy.deleteSync(recursive: true));
        copyTree(.new(fixturePath), copy);
        Future<FinderResult> run() =>
            Ciach(.new(rootPath: copy.path, includeGlobs: fixture)).run();

        final first = await run();
        expect(names(first.unused), containsAll(['_ping', '_Chicken']));
        removeDeclarations(first.unused, copy.path);

        final second = await run();
        expect(names(second.unused.whereNot((d) => d.removalBlocked)), isEmpty);
        expect(names(second.docOnly), isEmpty);
      },
    );
  });
}
