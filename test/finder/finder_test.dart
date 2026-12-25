/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:pro_lsp/pro_lsp.dart' show SymbolKind;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  setUpAll(resolveExample);

  const unusedByDefault = {
    'danglingFunction',
    '_danglingPrivate',
    'unusedConstant',
    'staleCounter',
    '_referencesOnlyInDocs',
    'UsedClass.named',
    'UsedClass.shout',
    'UsedClass.unusedMethod',
    'UsedClass._unusedField',
    // An unused class is reported without its members and constructors.
    'UnusedClass',
    'FullyDeadClass',
    // Code uses the class only as a type.
    'ReferencedAsTypeOnly.new',
    'Animal.sound',
    'Direction.south',
    'Direction.west',
    'Loud.whisper',
    'IntExtras.tripled',
    'Vector2.-',
    // Private constructors are reported like any other dead code.
    'SoleMarker._',
    'MultiCtor._unused',
    'ParamCtor._',
  };

  test(
    'reports exactly the unused declarations, and those that only a doc comment mentions, by default',
    () async {
      check(await runFinder())
        ..unused.qualifiedNames.unorderedEquals(unusedByDefault)
        ..docOnly.qualifiedNames.deepEquals(['_docOnlyMentioned']);
    },
  );

  test(
    'hints at `abstract final class` only for the sole zero-parameter prevent-instantiation constructor',
    () async {
      final result = await runFinder();
      check(result.unused.where((d) => d.hint != null)).single
        ..has('qualifiedName', (d) => d.qualifiedName).equals('SoleMarker._')
        ..hint.isNotNull().contains('abstract final class')
        // The class has no final instance fields, so `--remove` can delete it.
        ..removalBlocked.isFalse;
    },
  );

  test('spans multiple files, one group per file in the report', () async {
    final result = await runFinder();
    check(result.unused.map((d) => d.filePath).toSet()).deepEquals({
      'lib/extensions.dart',
      'lib/greeting.dart',
      'lib/orphans.dart',
      'lib/private_ctors.dart',
      'lib/shapes.dart',
      'lib/user.dart',
    });
  });

  test('--no-public reports only private declarations', () async {
    check(await findUnused(includePublic: false)).deepEquals({
      '_danglingPrivate',
      '_referencesOnlyInDocs',
      'UsedClass._unusedField',
      'SoleMarker._',
      'MultiCtor._unused',
      'ParamCtor._',
    });
  });

  test('including overrides also reports the @override method', () async {
    check(
      await findUnused(skipOverrides: false),
    ).deepEquals({...unusedByDefault, 'Dog.sound'});
  });

  test(
    'the kind filter selects the unused declarations of the kind, and an enum value is not an enum',
    () async {
      const expected = <SymbolKind, Set<String>>{
        .class$: {'UnusedClass', 'FullyDeadClass'},
        .enumMember: {'Direction.south', 'Direction.west'},
        .enum$: {},
      };
      check({
        for (final kind in expected.keys) kind: await findUnused(kinds: {kind}),
      }).deepEquals(expected);
    },
  );

  test('reports an unused enum value under the enum-value kind', () async {
    final result = await runFinder();
    check(
      result.unused.where((d) => d.kind == .enumMember),
    ).qualifiedNames.deepEquals(['Direction.south', 'Direction.west']);
  });

  test('exclude globs remove files from the scan', () async {
    // Excluding lib leaves only bin/app.dart, whose only declaration is the
    // skipped `main`, so nothing is reported.
    check(await findUnused(exclude: ['lib/**'])).isEmpty;
  });

  test('a reference from inside its own span keeps nothing alive', () async {
    // `_countdown` and `Walker._depth` only call themselves, and `Chain` is
    // named only by its own field, which is removed with it. `factorial` and
    // `Walker._step` call themselves as well, but something else calls them,
    // so they stay.
    check(
      await findUnused(
        include: ['lib/scenarios/self_references.dart'],
        exclude: const [],
      ),
    ).deepEquals({'_countdown', 'Walker._depth', 'Chain'});
  });

  test('test and test-group calls are not declarations', () async {
    final result = await runFinder(
      include: const ['lib/scenarios/test_calls.dart'],
      exclude: const [],
    );
    check(result)
      ..unused.qualifiedNames.deepEquals(['deadLocalHelper', 'deadNextToTests'])
      ..docOnly.isEmpty;
  });
}
