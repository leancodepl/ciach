/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/dart_analyze.dart';
import '../support/example_package.dart';

void main() {
  const fixture = [
    'lib/scenarios/type_aliases.dart',
    'lib/scenarios/type_aliases_uses.dart',
  ];

  Future<FinderResult> run(
    String rootPath, {
    Set<SymbolKind> kinds = FinderOptions.defaultKinds,
  }) => Ciach(
    .new(rootPath: rootPath, includeGlobs: fixture, kinds: kinds),
  ).run();

  test(
    'reports each unused type alias as a `typedef`, and a mixin application class as a `class`',
    () async {
      final result = await run(examplePath);

      check([
        for (final d in result.unused) (d.qualifiedName, d.kind.label),
      ]).deepEquals([
        ('OnlyAliased', 'class'),
        ('DeadAlias', 'typedef'),
        ('DeadCallback', 'typedef'),
        ('DeadCompare', 'typedef'),
        ('DeadPair', 'typedef'),
        ('_DeadPrivate', 'typedef'),
        ('Trait', 'mixin'),
        ('DeadMixed', 'class'),
      ]);
    },
  );

  test('`--kinds=typedef` reports only the type aliases', () async {
    final result = await run(examplePath, kinds: {.object});

    check(result.unused).qualifiedNames.deepEquals([
      'DeadAlias',
      'DeadCallback',
      'DeadCompare',
      'DeadPair',
      '_DeadPrivate',
    ]);
  });

  test(
    '`--remove` deletes the unused type aliases and leaves code that compiles',
    () async {
      final copy = copyExample();

      removeDeclarations((await run(copy.path)).unused, copy.path);

      check(
        File(p.join(copy.path, fixture.first)).readAsStringSync(),
      ).doesNotContain('Dead');
      await checkAnalyzes(p.join(copy.path, 'lib', 'scenarios'));
      check((await run(copy.path)).unused).isEmpty;
    },
  );
}
