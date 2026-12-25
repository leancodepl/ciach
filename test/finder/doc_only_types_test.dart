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
import 'package:ciach/src/remove/remover.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/copy_tree.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/temp_dir.dart';

void main() {
  setUpAll(resolveExample);

  group('doc-only types', () {
    const fixture = ['lib/scenarios/doc_only_types.dart'];

    for (final transitive in [false, true]) {
      test(
        'reports a doc-only type with unused members once and blocks its removal (transitive: $transitive)',
        () async {
          final result = await runFinder(
            include: fixture,
            exclude: const [],
            transitive: transitive,
          );
          check(result)
            ..docOnly.qualifiedNames.unorderedEquals({'Bare', 'Tinted'})
            ..unused
                .has(
                  'names, hints and whether the removal is blocked',
                  (ds) => ds.map(
                    (d) => (d.qualifiedName, d.hint, d.removalBlocked),
                  ),
                )
                .unorderedEquals({
                  ('SafeInset', Verdict.docOnlyTypeHint, true),
                  ('Hue', Verdict.docOnlyTypeHint, true),
                  ('Padded', Verdict.docOnlyTypeHint, true),
                  ('Shade.tint', Verdict.overriddenHint, true),
                });
        },
      );
    }

    test('--remove keeps a doc-only type and its members', () async {
      final copy = createTempDir();
      copyTree(.new(examplePath), copy);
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
