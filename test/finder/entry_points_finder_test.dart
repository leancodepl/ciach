/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/src/conventions/entry_points.dart';
import 'package:ciach/src/finder.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:collection/collection.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/finder_log.dart';

void main() {
  setUpAll(resolveExample);

  group('entry points', () {
    const file = 'lib/scenarios/entry_points.dart';
    const fixture = [file, 'lib/scenarios/entry_points/**', 'test/**'];

    Future<FinderResult> runEntryPoints({
      List<EntryPoint> entryPoints = const [],
    }) => runFinder(
      include: fixture,
      exclude: const [],
      entryPoints: entryPoints,
    );

    /// Returns the names of the findings in each file.
    Map<String, Set<String>> namesByFile(FinderResult result) => {
      for (final MapEntry(key: path, value: findings)
          in result.unused.groupListsBy((d) => d.filePath).entries)
        path: {for (final d in findings) d.qualifiedName},
    };

    // The path exempts `testExecutable` in this file, and nothing else.
    const nextToConfig = {
      'lib/scenarios/entry_points/flutter_test_config.dart': {
        'deadHelperNextToConfig',
      },
    };

    test('exempts a declaration by file and name only', () async {
      check(namesByFile(await runEntryPoints())).deepEquals({
        file: {
          // Wrong file.
          'testExecutable',
          'integrationMain',
          'bootstrap',
          // Reported without their members.
          'Plugin',
          'Parked',
          'ParkedCard',
          'ParkedSlot',
        },
        ...nextToConfig,
      });
    });

    test(
      'a project lists its own, by file and name, member, or bare name',
      () async {
        final result = await runEntryPoints(
          entryPoints: [
            .fromConfig('integrationMain', files: [file]),
            .fromConfig('Plugin.registerWith', files: ['**/entry_points.dart']),
            .fromConfig('bootstrap'),
          ],
        );

        check(namesByFile(result)).deepEquals({
          file: {
            'testExecutable',
            // The member rule keeps the type it lives in — the generated call
            // names it too — but not the type's other members.
            'Plugin.other',
            'Parked',
            'ParkedCard',
            'ParkedSlot',
          },
          ...nextToConfig,
        });
      },
    );

    test(
      'a rule naming a constructor as the report prints it keeps the class, but not its other constructor',
      () async {
        Future<Iterable<String>> parkedWith(String rule) async =>
            (await runEntryPoints(entryPoints: [.fromConfig(rule)])).unused
                .where((d) => d.container == 'Parked')
                .map((d) => d.qualifiedName);

        check({
          for (final rule in ['Parked.new', 'Parked.make'])
            rule: await parkedWith(rule),
        }).deepEquals({
          'Parked.new': ['Parked.make'],
          'Parked.make': ['Parked.new'],
        });
      },
    );

    test(
      'a rule naming a class keeps its unnamed constructor but not its named constructors or other members',
      () async {
        final result = await runEntryPoints(
          entryPoints: [.fromConfig('ParkedCard'), .fromConfig('ParkedSlot')],
        );

        check(
          result.unused
              .map((d) => d.qualifiedName)
              .where((name) => name.startsWith('Parked')),
        ).unorderedEquals([
          // No rule names `Parked`.
          'Parked',
          'ParkedCard.blank',
          'ParkedCard.flip',
        ]);
      },
    );

    test(
      'a rule naming a class keeps its unnamed constructor when only constructors are reported',
      () async {
        final result = await runFinder(
          include: const [file],
          exclude: const [],
          kinds: {.constructor},
          entryPoints: [.fromConfig('ParkedCard'), .fromConfig('ParkedSlot')],
        );

        check(result.unused).qualifiedNames.unorderedEquals([
          // No rule names `Parked`.
          'Parked.new',
          'Parked.make',
          'ParkedCard.blank',
        ]);
      },
    );

    test(
      'a project rule whose globs match no scanned file changes nothing',
      () async {
        final result = await runEntryPoints(
          entryPoints: [
            .fromConfig('bootstrap', files: ['bin/**']),
          ],
        );
        check(
          namesByFile(result),
        ).deepEquals(namesByFile(await runEntryPoints()));
      },
    );

    test('narrates each skipped entry point other than main', () async {
      final lines = finderLog(.FINE);
      // A scan of its own: a result that `runFinder` cached logs nothing.
      await Ciach(
        .new(
          rootPath: examplePath,
          includeGlobs: fixture,
          transitive: false,
          entryPoints: [
            .fromConfig('bootstrap'),
            .fromConfig('Plugin.registerWith'),
            .fromConfig('ParkedCard'),
          ],
        ),
      ).run();

      check(lines)
        ..has(
          'skipped',
          (lines) => lines.where((l) => l.startsWith('Skipped ')),
        ).deepEquals([
          'Skipped $file:19 Plugin: declares the entry point Plugin.registerWith.',
          'Skipped $file:20 Plugin.registerWith: listed under `entry-points` in the config file.',
          'Skipped $file:25 bootstrap: listed under `entry-points` in the config file.',
          'Skipped $file:35 ParkedCard: listed under `entry-points` in the config file.',
          'Skipped $file:36 ParkedCard.new: the unnamed constructor of the entry point ParkedCard.',
          'Skipped lib/scenarios/entry_points/flutter_test_config.dart:4 testExecutable: called by the `flutter test` bootstrap.',
          'Skipped test/flutter_test_config.dart:6 testExecutable: called by the `flutter test` bootstrap.',
        ])
        ..not(.it()..any(.it()..contains(' main:')));
    });
  });
}
