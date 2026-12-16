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
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/copy_tree.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  final fixturePath = examplePath;

  setUpAll(resolveExample);

  group('dead types', () {
    const fixture = ['lib/scenarios/dead_types.dart'];

    for (final transitive in [false, true]) {
      test(
        'an unused class, mixin, extension type or enum is reported without its members (transitive: $transitive)',
        () async {
          final result = await runFinder(
            include: fixture,
            exclude: const [],
            transitive: transitive,
          );
          expect(
            [
              for (final d in result.unused)
                (d.qualifiedName, d.kind.label, d.removalBlocked),
            ],
            [
              ('DeadBox', 'class', false),
              ('DeadTrait', 'mixin', false),
              ('DeadId', 'extension type', false),
              ('DeadLevel', 'enum', false),
            ],
          );
        },
      );
    }

    test('--remove deletes each unused type and its members', () async {
      final copy = Directory.systemTemp.createTempSync('ciach_dead_types_');
      addTearDown(() => copy.deleteSync(recursive: true));
      copyTree(.new(fixturePath), copy);
      final file = File(p.join(copy.path, fixture.single));
      Future<FinderResult> run() =>
          Ciach(.new(rootPath: copy.path, includeGlobs: fixture)).run();

      removeDeclarations((await run()).unused, copy.path);

      expect(
        file.existsSync() ? file.readAsStringSync() : '',
        isNot(contains('Dead')),
      );
      expect((await run()).unused, isEmpty);
    });
  });

  test(
    'a member of a private type is reported as private, unless a public declaration exposes the type',
    () async {
      final result = await runFinder(
        include: const ['lib/scenarios/private_types.dart'],
        exclude: const [],
      );
      expect(
        [for (final d in result.unused) (d.qualifiedName, d.isPrivate)],
        [
          ('_Settings.new', true),
          ('_Settings.reset', true),
          ('_Painter.repaint', true),
          ('_Doubling.quadrupled', true),
          ('_Level.isLow', true),
          ('_Id.next', true),
          ('_Root.deep', false),
          ('_Root.helper', true),
          // Only its `implements` clause uses it, so it goes as a whole.
          ('_Measured', true),
          ('_Host.host', false),
          ('_Aliased.new', false),
          ('_Aliased.create', false),
          ('_Aliased.aliased', false),
          ('_Aliased.util', false),
          ('_PartAliased.partAliased', false),
          ('_InPart.parted', false),
          ('_Tier.isTop', false),
          ('_Tool.use', false),
          ('_Tool.make', true),
          ('_Tool.part', false),
          ('_Part.fit', false),
          ('_Item.weigh', false),
          ('_Gauge.calibrate', false),
          ('_Crate.create', true),
          ('_Crate.open', false),
          ('_Visited.visit', false),
          ('_Held.grip', false),
        ],
      );
    },
  );

  test('--no-public reports the members of a private type', () async {
    final result = await runFinder(
      includePublic: false,
      include: const ['lib/scenarios/private_types.dart'],
      exclude: const [],
    );
    expect(result.unused.map((d) => d.qualifiedName), [
      '_Settings.new',
      '_Settings.reset',
      '_Painter.repaint',
      '_Doubling.quadrupled',
      '_Level.isLow',
      '_Id.next',
      '_Root.helper',
      '_Tool.make',
      '_Crate.create',
    ]);
  });

  for (final (option, includePublic) in [
    ('--no-public', false),
    ('--public', true),
  ]) {
    test(
      '$option keeps the members of a private class that a public function of an exported package returns',
      () async {
        final result = await runFinder(
          exportedPackages: const ['**'],
          includePublic: includePublic,
          include: const ['lib/scenarios/private_types_leaked.dart'],
          exclude: const [],
        );
        expect(result.unused.map((d) => d.qualifiedName), ['_Tool._spare']);
      },
    );
  }
}
