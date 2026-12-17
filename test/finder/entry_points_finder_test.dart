/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:ciach/src/conventions/entry_points.dart';
import 'package:ciach/src/finder.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/util/log.dart';
import 'package:test/test.dart';

import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  final fixturePath = examplePath;

  setUpAll(resolveExample);

  group('entry points', () {
    const fixture = [
      'lib/scenarios/entry_points.dart',
      'lib/scenarios/entry_points/**',
      'test/**',
    ];

    Future<FinderResult> runEntryPoints({
      List<EntryPoint> entryPoints = const [],
    }) => runFinder(
      include: fixture,
      exclude: const [],
      entryPoints: entryPoints,
    );

    /// `path:qualifiedName`, since the fixture has two `testExecutable`s.
    Set<String> located(FinderResult result) => {
      for (final d in result.unused) '${d.filePath}:${d.qualifiedName}',
    };

    test('exempts a declaration by file and name only', () async {
      expect(located(await runEntryPoints()), {
        // Wrong file.
        'lib/scenarios/entry_points.dart:testExecutable',
        'lib/scenarios/entry_points.dart:integrationMain',
        // Reported without its members.
        'lib/scenarios/entry_points.dart:Plugin',
        'lib/scenarios/entry_points.dart:bootstrap',
        // Unused classes, also reported without their members.
        'lib/scenarios/entry_points.dart:Parked',
        'lib/scenarios/entry_points.dart:ParkedCard',
        'lib/scenarios/entry_points.dart:ParkedSlot',
        // The right file exempts `testExecutable` whatever its shape, and
        // nothing beside it.
        'lib/scenarios/entry_points/flutter_test_config.dart:deadHelperNextToConfig',
      });
    });

    test(
      'a project lists its own, by file and name, member, or bare name',
      () async {
        final result = await runEntryPoints(
          entryPoints: [
            .fromConfig(
              'integrationMain',
              files: ['lib/scenarios/entry_points.dart'],
            ),
            .fromConfig('Plugin.registerWith', files: ['**/entry_points.dart']),
            .fromConfig('bootstrap'),
          ],
        );

        expect(located(result), {
          'lib/scenarios/entry_points.dart:testExecutable',
          // The member rule keeps the type it lives in — the generated call
          // names it too — but not the type's other members.
          'lib/scenarios/entry_points.dart:Plugin.other',
          'lib/scenarios/entry_points.dart:Parked',
          'lib/scenarios/entry_points.dart:ParkedCard',
          'lib/scenarios/entry_points.dart:ParkedSlot',
          'lib/scenarios/entry_points/flutter_test_config.dart:deadHelperNextToConfig',
        });
      },
    );

    test('a constructor rule uses the name the report prints', () async {
      /// Returns the `Parked` constructors still reported with [rule] set.
      Future<Set<String>> parked(String rule) async =>
          located(await runEntryPoints(entryPoints: [.fromConfig(rule)]))
              .where(
                (d) => d.startsWith('lib/scenarios/entry_points.dart:Parked.'),
              )
              .toSet();

      // Like any member rule, a constructor rule also keeps its class.
      expect(await parked('Parked.new'), {
        'lib/scenarios/entry_points.dart:Parked.make',
      });
      expect(await parked('Parked.make'), {
        'lib/scenarios/entry_points.dart:Parked.new',
      });
    });

    test(
      'a rule naming a class keeps its unnamed constructor but not its named constructors or other members',
      () async {
        final result = await runEntryPoints(
          entryPoints: [.fromConfig('ParkedCard'), .fromConfig('ParkedSlot')],
        );

        expect(
          located(result).where((d) => d.contains(':Parked')),
          unorderedEquals([
            // No rule names `Parked`.
            'lib/scenarios/entry_points.dart:Parked',
            'lib/scenarios/entry_points.dart:ParkedCard.blank',
            'lib/scenarios/entry_points.dart:ParkedCard.flip',
          ]),
        );
      },
    );

    test(
      'a rule naming a class keeps its unnamed constructor when only constructors are reported',
      () async {
        final result = await runFinder(
          include: ['lib/scenarios/entry_points.dart'],
          exclude: const [],
          kinds: {.constructor},
          entryPoints: [.fromConfig('ParkedCard'), .fromConfig('ParkedSlot')],
        );

        expect(located(result), {
          // No rule names `Parked`.
          'lib/scenarios/entry_points.dart:Parked.new',
          'lib/scenarios/entry_points.dart:Parked.make',
          'lib/scenarios/entry_points.dart:ParkedCard.blank',
        });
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
        expect(
          located(result),
          contains('lib/scenarios/entry_points.dart:bootstrap'),
        );
      },
    );

    test('narrates each skipped entry point other than main', () async {
      final lines = <String>[];
      final level = Logger.root.level;
      Logger.root.level = .FINE;
      final logging = Logger.root.onRecord
          .where((r) => r.loggerName == 'ciach.finder')
          .listen((r) => lines.add(r.message));
      addTearDown(() {
        Logger.root.level = level;
        return logging.cancel();
      });
      // A scan of its own: a result that `runFinder` cached logs nothing.
      await Ciach(
        .new(
          rootPath: fixturePath,
          includeGlobs: fixture,
          transitive: false,
          entryPoints: [
            .fromConfig('bootstrap'),
            .fromConfig('Plugin.registerWith'),
            .fromConfig('ParkedCard'),
          ],
        ),
      ).run();

      final skipped = lines.where((l) => l.startsWith('Skipped ')).toList();
      const plugin =
          'Skipped lib/scenarios/entry_points.dart:19 Plugin: declares the entry point Plugin.registerWith.';
      const registerWith =
          'Skipped lib/scenarios/entry_points.dart:20 Plugin.registerWith: '
          'listed under `entry-points` in the config file.';
      const bootstrap =
          'Skipped lib/scenarios/entry_points.dart:25 bootstrap: listed under `entry-points` in the config file.';
      const parkedCard =
          'Skipped lib/scenarios/entry_points.dart:35 ParkedCard: listed under `entry-points` in the config file.';
      const parkedCardNew =
          'Skipped lib/scenarios/entry_points.dart:36 ParkedCard.new: the unnamed constructor of the entry point ParkedCard.';
      const byShape =
          'Skipped lib/scenarios/entry_points/flutter_test_config.dart:4 '
          'testExecutable: called by the `flutter test` bootstrap.';
      const real =
          'Skipped test/flutter_test_config.dart:6 testExecutable: called by the `flutter test` bootstrap.';
      expect(skipped, [
        plugin,
        registerWith,
        bootstrap,
        parkedCard,
        parkedCardNew,
        byShape,
        real,
      ]);
      expect(lines, isNot(contains(contains(' main:'))));
    });
  });
}
