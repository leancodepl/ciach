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
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  setUpAll(resolveExample);

  test('reports exactly the expected unused declarations by default', () async {
    check(await findUnused()).deepEquals({
      'danglingFunction',
      '_danglingPrivate',
      'unusedConstant',
      'staleCounter',
      '_referencesOnlyInDocs',
      'UsedClass.named',
      'UsedClass.shout',
      'UsedClass.unusedMethod',
      'UsedClass._unusedField',
      // An unused class is reported without its members.
      'UnusedClass',
      // A fully dead class is reported as the whole CLASS, not just its
      // constructor (which is removed with it).
      'FullyDeadClass',
      // Referenced only as a type: the class is used, only its constructor is
      // reported.
      'ReferencedAsTypeOnly.new',
      'Animal.sound',
      'Direction.south',
      'Direction.west',
      'Loud.whisper',
      'IntExtras.tripled',
      'Vector2.-',
      // Private constructors are reported like any other dead code. The sole,
      // zero-parameter `SoleMarker._()` also carries a prevent-instantiation
      // hint (asserted separately below).
      'SoleMarker._',
      'MultiCtor._unused',
      'ParamCtor._',
    });
  });

  test('does not report a `call` method that an invoked object uses', () async {
    final unused = await findUnused();
    check(unused).doesNotContain('Multiplier.call');
    // The rest of the fixture is genuinely used.
    check(unused)
      ..doesNotContain('Multiplier')
      ..doesNotContain('Multiplier.new')
      ..doesNotContain('Multiplier.factor');
  });

  test('reports unused private constructors like any other dead code', () async {
    final unused = await findUnused();
    // A sole, zero-parameter `Foo._()` is no longer special-cased away -> it is
    // reported as unused.
    check(unused).contains('SoleMarker._');
    // One of two private constructors -> genuinely dead, reported (`_used` is
    // referenced by `describe`).
    check(unused)
      ..contains('MultiCtor._unused')
      ..doesNotContain('MultiCtor._used');
    // Sole private constructor that takes parameters -> also reported.
    check(unused).contains('ParamCtor._');
    // The classes themselves are kept alive by their static references.
    check(unused)
      ..doesNotContain('SoleMarker')
      ..doesNotContain('MultiCtor')
      ..doesNotContain('ParamCtor');
  });

  test(
    'hints at `abstract final class` only for the sole zero-parameter prevent-instantiation constructor',
    () async {
      final result = await runFinder();
      UnusedDeclaration byQualified(String qualified) =>
          result.unused.firstWhere((d) => d.qualifiedName == qualified);
      // The prevent-instantiation shape (sole, zero-parameter `Foo._()`) carries
      // the hint.
      final marker = byQualified('SoleMarker._');
      check(marker.hint).isNotNull();
      check(marker.hint).isNotNull().contains('abstract final class');
      // Removal is not blocked (no final instance fields), so it stays a normal,
      // removable finding.
      check(marker.removalBlocked).isFalse;
      // A private constructor that is not the sole zero-parameter shape carries
      // no hint.
      check(byQualified('MultiCtor._unused').hint).isNull;
      check(byQualified('ParamCtor._').hint).isNull;
    },
  );

  test(
    'reports a declaration only mentioned in a doc comment link as doc-only, not unused',
    () async {
      final docOnly = await findDocOnly();
      check(docOnly).contains('_docOnlyMentioned');
      final unused = await findUnused();
      check(unused).doesNotContain('_docOnlyMentioned');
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

  test('reports constructors without repeating the class name', () async {
    final unused = await findUnused();
    // Named constructor: `Class.ctor`, not `Class.Class.ctor`.
    check(unused)
      ..contains('UsedClass.named')
      ..doesNotContain('UsedClass.UsedClass.named');
    // Unnamed constructor of a still-live class: `Class.new`.
    check(unused).contains('ReferencedAsTypeOnly.new');
  });

  test(
    'a fully dead class is reported as the class, not its constructor',
    () async {
      final unused = await findUnused();
      // The whole class is dead: report it once, as the class.
      check(unused).contains('FullyDeadClass');
      // Its unnamed constructor is not reported separately — the class removal
      // takes the constructor with it, so a stray `FullyDeadClass.new` finding
      // would be a redundant (and, on removal, build-breaking) double report.
      check(unused).doesNotContain('FullyDeadClass.new');
    },
  );

  test('does not flag used, entry-point, or override declarations', () async {
    final unused = await findUnused();
    // Referenced within the package, so not unused.
    check(unused)
      ..doesNotContain('registerHandlers')
      ..doesNotContain('_internalHelper')
      ..doesNotContain('usedConstant')
      ..doesNotContain('visitCount')
      ..doesNotContain('UsedClass')
      ..doesNotContain('UsedClass.greet')
      ..doesNotContain('UsedClass._format')
      ..doesNotContain('UsedClass.name')
      ..doesNotContain('UsedClass.nickname')
      ..doesNotContain('IntExtras.doubled')
      ..doesNotContain('IntExtras')
      ..doesNotContain('Loud')
      ..doesNotContain('Loud.emphasize')
      ..doesNotContain('Direction')
      ..doesNotContain('Direction.north')
      ..doesNotContain('Direction.east');
    // Cross-file references from bin/app.dart keep these alive.
    check(unused)
      ..doesNotContain('Animal')
      ..doesNotContain('Dog')
      ..doesNotContain('Dog.pace')
      ..doesNotContain('Vector2');
    // `main` is an entry point and is always skipped.
    check(unused).doesNotContain('main');
    // So is `testExecutable` in test/flutter_test_config.dart.
    check(unused).doesNotContain('testExecutable');
    // Skipped because it is annotated with @override.
    check(unused).doesNotContain('Dog.sound');
  });

  test('--no-public reports only private declarations', () async {
    check(await findUnused(includePublic: false)).deepEquals({
      '_danglingPrivate',
      '_referencesOnlyInDocs',
      'UsedClass._unusedField',
      // Private constructors are private declarations, reported like any other
      // dead code.
      'SoleMarker._',
      'MultiCtor._unused',
      'ParamCtor._',
    });
  });

  test('including overrides also reports the @override method', () async {
    final unused = await findUnused(skipOverrides: false);
    check(unused)
      ..contains('Dog.sound')
      ..contains('Animal.sound');
  });

  test('kind filter narrows results to the requested kinds', () async {
    check(
      await findUnused(kinds: {.class$}),
    ).deepEquals({'UnusedClass', 'FullyDeadClass'});
  });

  test(
    'reports unused enum values under the enum-value kind, not enum',
    () async {
      final result = await runFinder();
      final enumValues = {
        for (final d in result.unused)
          if (d.kind == .enumMember) d.qualifiedName,
      };
      check(enumValues).deepEquals({'Direction.south', 'Direction.west'});
      final enumTypes = {
        for (final d in result.unused)
          if (d.kind == .enum$) d.qualifiedName,
      };
      check(enumTypes)
        ..doesNotContain('Direction.south')
        ..doesNotContain('Direction.west');
    },
  );

  test(
    'enum-value kind filter selects unused enum values, enum does not',
    () async {
      check(
        await findUnused(kinds: {.enumMember}),
      ).deepEquals({'Direction.south', 'Direction.west'});
      // `-k enum` no longer picks them up; the fixture has no unused enum type.
      check(await findUnused(kinds: {.enum$})).isEmpty;
    },
  );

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
    check(
      result.unused.map((d) => d.qualifiedName),
    ).deepEquals(['deadLocalHelper', 'deadNextToTests']);
    check(result.docOnly).isEmpty;
  });
}
