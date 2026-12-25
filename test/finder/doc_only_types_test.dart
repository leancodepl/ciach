/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/finder.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/remove/remover.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/copy_tree.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/temp_dir.dart';

void main() {
  final fixturePath = examplePath;

  setUpAll(resolveExample);

  group('doc-only types', () {
    const fixture = ['lib/scenarios/doc_only_types.dart'];

    Set<({String name, bool removalBlocked, String? hint})> findings(
      FinderResult result,
    ) => {
      for (final d in result.unused)
        (name: d.qualifiedName, removalBlocked: d.removalBlocked, hint: d.hint),
    };

    for (final transitive in [false, true]) {
      test(
        'reports a doc-only type with unused members once and blocks its removal (transitive: $transitive)',
        () async {
          final result = await runFinder(
            include: fixture,
            exclude: const [],
            transitive: transitive,
          );
          check(
            result.docOnly.map((d) => d.qualifiedName).toSet(),
          ).deepEquals({'Bare', 'Tinted'});
          check(findings(result)).deepEquals({
            (
              name: 'SafeInset',
              removalBlocked: true,
              hint: Verdict.docOnlyTypeHint,
            ),
            (name: 'Hue', removalBlocked: true, hint: Verdict.docOnlyTypeHint),
            (
              name: 'Padded',
              removalBlocked: true,
              hint: Verdict.docOnlyTypeHint,
            ),
            (
              name: 'Shade.tint',
              removalBlocked: true,
              hint: Verdict.overriddenHint,
            ),
          });
        },
      );
    }

    test('--remove keeps a doc-only type and its members', () async {
      final copy = createTempDir();
      copyTree(.new(fixturePath), copy);
      final file = File(p.join(copy.path, fixture.single));
      final before = file.readAsStringSync();

      final result = await Ciach(
        .new(rootPath: copy.path, includeGlobs: fixture),
      ).run();
      check(result.unused).isNotEmpty;
      removeDeclarations(result.unused, copy.path);

      check(file.readAsStringSync()).equals(before);
    });
  });
}
