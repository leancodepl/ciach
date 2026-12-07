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

import 'dart:io';

import 'package:ciach/src/conventions/entry_points.dart';
import 'package:ciach/src/finder.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/remove/remover.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/source/clause_entries.dart';
import 'package:ciach/src/util/log.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show SymbolKind;
import 'package:test/test.dart';

import '../support/copy_tree.dart';
import '../support/sdk_version.dart';

/// Whether the analysis server of the SDK that runs the tests misses the
/// references that the recovery finds. Dart 3.14.0 fixes
/// [dart-lang/sdk#63903] and [dart-lang/sdk#63944], so its server finds these
/// references itself, and the recovery reports nothing.
///
/// [dart-lang/sdk#63903]: https://github.com/dart-lang/sdk/issues/63903
/// [dart-lang/sdk#63944]: https://github.com/dart-lang/sdk/issues/63944
final _serverMissesReferences = sdkVersion < .new(3, 14, 0);

void main() {
  // The example package doubles as the test fixture: a real `sample_pkg`
  // package with a known mix of used and unused declarations.
  final fixturePath = p.join(Directory.current.path, 'example');

  setUpAll(() async {
    // The fixture is a real package; the analysis server needs its
    // package_config.json to resolve `package:sample_pkg/...` imports.
    final config = File(
      p.join(fixturePath, '.dart_tool', 'package_config.json'),
    );
    if (!config.existsSync()) {
      final result = await Process.run(Platform.resolvedExecutable, [
        'pub',
        'get',
      ], workingDirectory: fixturePath);
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    }
  });

  Future<FinderResult> runFinder({
    bool includePublic = true,
    bool skipOverrides = true,
    Set<SymbolKind>? kinds,
    // The scenario fixtures under lib/scenarios/ are scanned only by their
    // dedicated tests; exclude them from the default-run assertions.
    List<String> exclude = const ['lib/scenarios/**'],
    List<String> include = const [],
    List<EntryPoint> entryPoints = const [],
    bool transitive = false,
    List<String> exportedPackages = const [],
  }) => Ciach(
    .new(
      rootPath: fixturePath,
      includePublic: includePublic,
      exportedPackages: exportedPackages,
      skipOverrides: skipOverrides,
      kinds: kinds ?? FinderOptions.defaultKinds,
      excludeGlobs: exclude,
      includeGlobs: include,
      entryPoints: entryPoints,
      transitive: transitive,
    ),
  ).run();

  Future<Set<String>> findUnused({
    bool includePublic = true,
    bool skipOverrides = true,
    Set<SymbolKind>? kinds,
    List<String> exclude = const ['lib/scenarios/**'],
    List<String> include = const [],
  }) async {
    final result = await runFinder(
      includePublic: includePublic,
      skipOverrides: skipOverrides,
      kinds: kinds,
      exclude: exclude,
      include: include,
    );
    return result.unused.map((d) => d.qualifiedName).toSet();
  }

  Future<Set<String>> findDocOnly({bool includePublic = true}) async {
    final result = await runFinder(includePublic: includePublic);
    return result.docOnly.map((d) => d.qualifiedName).toSet();
  }

  UnusedDeclaration? findByQualified(FinderResult result, String qualified) =>
      result.unused.firstWhereOrNull((d) => d.qualifiedName == qualified);

  test('reports exactly the expected unused declarations by default', () async {
    expect(await findUnused(), {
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
    expect(unused, isNot(contains('Multiplier.call')));
    // The rest of the fixture is genuinely used.
    expect(unused, isNot(contains('Multiplier')));
    expect(unused, isNot(contains('Multiplier.new')));
    expect(unused, isNot(contains('Multiplier.factor')));
  });

  test('reports unused private constructors like any other dead code', () async {
    final unused = await findUnused();
    // A sole, zero-parameter `Foo._()` is no longer special-cased away -> it is
    // reported as unused.
    expect(unused, contains('SoleMarker._'));
    // One of two private constructors -> genuinely dead, reported (`_used` is
    // referenced by `describe`).
    expect(unused, contains('MultiCtor._unused'));
    expect(unused, isNot(contains('MultiCtor._used')));
    // Sole private constructor that takes parameters -> also reported.
    expect(unused, contains('ParamCtor._'));
    // The classes themselves are kept alive by their static references.
    expect(unused, isNot(contains('SoleMarker')));
    expect(unused, isNot(contains('MultiCtor')));
    expect(unused, isNot(contains('ParamCtor')));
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
      expect(marker.hint, isNotNull);
      expect(marker.hint, contains('abstract final class'));
      // Removal is not blocked (no final instance fields), so it stays a normal,
      // removable finding.
      expect(marker.removalBlocked, isFalse);
      // A private constructor that is not the sole zero-parameter shape carries
      // no hint.
      expect(byQualified('MultiCtor._unused').hint, isNull);
      expect(byQualified('ParamCtor._').hint, isNull);
    },
  );

  test(
    'reports a declaration only mentioned in a doc comment link as doc-only, not unused',
    () async {
      final docOnly = await findDocOnly();
      expect(docOnly, contains('_docOnlyMentioned'));
      final unused = await findUnused();
      expect(unused, isNot(contains('_docOnlyMentioned')));
    },
  );

  test('spans multiple files, one group per file in the report', () async {
    final result = await runFinder();
    expect(result.unused.map((d) => d.filePath).toSet(), {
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
    expect(unused, contains('UsedClass.named'));
    expect(unused, isNot(contains('UsedClass.UsedClass.named')));
    // Unnamed constructor of a still-live class: `Class.new`.
    expect(unused, contains('ReferencedAsTypeOnly.new'));
  });

  test(
    'a fully dead class is reported as the class, not its constructor',
    () async {
      final unused = await findUnused();
      // The whole class is dead: report it once, as the class.
      expect(unused, contains('FullyDeadClass'));
      // Its unnamed constructor is not reported separately — the class removal
      // takes the constructor with it, so a stray `FullyDeadClass.new` finding
      // would be a redundant (and, on removal, build-breaking) double report.
      expect(unused, isNot(contains('FullyDeadClass.new')));
    },
  );

  test('does not flag used, entry-point, or override declarations', () async {
    final unused = await findUnused();
    // Referenced within the package, so not unused.
    expect(unused, isNot(contains('registerHandlers')));
    expect(unused, isNot(contains('_internalHelper')));
    expect(unused, isNot(contains('usedConstant')));
    expect(unused, isNot(contains('visitCount')));
    expect(unused, isNot(contains('UsedClass')));
    expect(unused, isNot(contains('UsedClass.greet')));
    expect(unused, isNot(contains('UsedClass._format')));
    expect(unused, isNot(contains('UsedClass.name')));
    expect(unused, isNot(contains('UsedClass.nickname')));
    expect(unused, isNot(contains('IntExtras.doubled')));
    expect(unused, isNot(contains('IntExtras')));
    expect(unused, isNot(contains('Loud')));
    expect(unused, isNot(contains('Loud.emphasize')));
    expect(unused, isNot(contains('Direction')));
    expect(unused, isNot(contains('Direction.north')));
    expect(unused, isNot(contains('Direction.east')));
    // Cross-file references from bin/app.dart keep these alive.
    expect(unused, isNot(contains('Animal')));
    expect(unused, isNot(contains('Dog')));
    expect(unused, isNot(contains('Dog.pace')));
    expect(unused, isNot(contains('Vector2')));
    // `main` is an entry point and is always skipped.
    expect(unused, isNot(contains('main')));
    // So is `testExecutable` in test/flutter_test_config.dart.
    expect(unused, isNot(contains('testExecutable')));
    // Skipped because it is annotated with @override.
    expect(unused, isNot(contains('Dog.sound')));
  });

  test('--no-public reports only private declarations', () async {
    expect(await findUnused(includePublic: false), {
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
    expect(unused, contains('Dog.sound'));
    expect(unused, contains('Animal.sound'));
  });

  test('kind filter narrows results to the requested kinds', () async {
    expect(await findUnused(kinds: {.class$}), {
      'UnusedClass',
      'FullyDeadClass',
    });
  });

  test(
    'reports unused enum values under the enum-value kind, not enum',
    () async {
      final result = await runFinder();
      final enumValues = {
        for (final d in result.unused)
          if (d.kind == .enumMember) d.qualifiedName,
      };
      expect(enumValues, {'Direction.south', 'Direction.west'});
      final enumTypes = {
        for (final d in result.unused)
          if (d.kind == .enum$) d.qualifiedName,
      };
      expect(enumTypes, isNot(contains('Direction.south')));
      expect(enumTypes, isNot(contains('Direction.west')));
    },
  );

  test(
    'enum-value kind filter selects unused enum values, enum does not',
    () async {
      expect(await findUnused(kinds: {.enumMember}), {
        'Direction.south',
        'Direction.west',
      });
      // `-k enum` no longer picks them up; the fixture has no unused enum type.
      expect(await findUnused(kinds: {.enum$}), isEmpty);
    },
  );

  test('exclude globs remove files from the scan', () async {
    // Excluding lib leaves only bin/app.dart, whose only declaration is the
    // skipped `main`, so nothing is reported.
    expect(await findUnused(exclude: ['lib/**']), isEmpty);
  });

  group('dead widget classes', () {
    // Scan only the widget fixture; cross-package references (e.g. the live
    // widget constructed in bin/app.dart) still resolve, since the analysis
    // server analyzes the whole package regardless of the candidate filter.
    Future<FinderResult> runWidgets() =>
        runFinder(include: ['lib/scenarios/widgets.dart'], exclude: const []);

    test(
      'reports a fully dead StatefulWidget as a class and couples its State',
      () async {
        final result = await runWidgets();
        final names = result.unused.map((d) => d.qualifiedName).toSet();
        // The widget class itself is reported (its only references are its own
        // constructor and the `State<DeadStatefulWidget>` pairing)...
        expect(names, contains('DeadStatefulWidget'));
        // ...but not its constructor, and not the paired private State subclass,
        // which is not independently "unused" (createState references it).
        expect(names, isNot(contains('DeadStatefulWidget.new')));
        expect(names, isNot(contains('_DeadStatefulWidgetState')));
        // The State subclass is instead coupled to the widget's removal, so
        // `--remove` deletes both and never leaves `State<DeadStatefulWidget>`
        // referring to a deleted type.
        final widget = result.unused.firstWhere(
          (d) => d.name == 'DeadStatefulWidget',
        );
        expect(widget.kind, SymbolKind.class$);
        expect(widget.coupledRemovals, isNotEmpty);
      },
    );

    for (final transitive in [false, true]) {
      test(
        'a dead widget whose State is used elsewhere is report-only (transitive: $transitive)',
        () async {
          final result = await runFinder(
            include: ['lib/scenarios/widgets.dart'],
            exclude: const [],
            transitive: transitive,
          );
          final widget = findByQualified(result, 'KeyedWidget')!;
          expect(widget.removalBlocked, isTrue);
          expect(widget.coupledRemovals, isEmpty);
          expect(findByQualified(result, '_KeyedWidgetState'), isNull);
        },
      );
    }

    test('couples a State declared in another file', () async {
      final result = await runFinder(
        include: [
          'lib/scenarios/widgets.dart',
          'lib/scenarios/widgets_state.dart',
        ],
        exclude: const [],
      );
      final widget = findByQualified(result, 'SplitWidget')!;
      expect(widget.removalBlocked, isFalse);
      expect(widget.coupledRemovals.map((c) => c.filePath), [
        'lib/scenarios/widgets_state.dart',
      ]);
      expect(findByQualified(result, 'SplitWidgetState'), isNull);
    });

    test(
      'blocks a widget whose State in another file is not scanned',
      () async {
        final result = await runWidgets();
        final widget = findByQualified(result, 'SplitWidget')!;
        expect(widget.removalBlocked, isTrue);
        expect(widget.coupledRemovals, isEmpty);
      },
    );

    test(
      'never flags a live widget-style class or the State stand-in',
      () async {
        final names = (await runWidgets()).unused
            .map((d) => d.qualifiedName)
            .toSet();
        // Constructed from bin/app.dart -> a real external use.
        expect(names, isNot(contains('LiveWidget')));
        // Used as the supertype of the paired State subclasses.
        expect(names, isNot(contains('State')));
      },
    );
  });

  group('dead members with overrides', () {
    // The fixture's types are kept alive from bin/app.dart.
    Future<FinderResult> runOverrides({bool withImplFile = true}) => runFinder(
      include: [
        'lib/scenarios/overrides.dart',
        if (withImplFile) 'lib/scenarios/overrides_impl.dart',
      ],
      exclude: const [],
    );

    UnusedDeclaration finding(FinderResult result, String name) =>
        result.unused.firstWhere((d) => d.qualifiedName == name);

    // A type that only `implements` clauses use is reported instead of its
    // dead members, and its finding carries their overrides.
    List<CoupledRemoval> overridesOf(UnusedDeclaration type) => [
      for (final removal in type.coupledRemovals)
        if (removal.kind != clauseCutKind) removal,
    ];

    test('couples every override of a dead member to its removal', () async {
      final result = await runOverrides();
      final prime = finding(result, 'Pump.prime');
      expect(prime.removalBlocked, isFalse);
      // `Piston.prime`, and `Turbine.prime` two levels down.
      expect(prime.coupledRemovals, hasLength(2));
      final names = result.unused.map((d) => d.qualifiedName).toSet();
      expect(names, isNot(contains('Piston.prime')));
      expect(names, isNot(contains('Turbine.prime')));
    });

    test('a call to an override keeps the member it overrides', () async {
      // Why an override needs no reference check of its own: the server
      // answers every member of an override family with the same references.
      final names = (await runOverrides()).unused.map((d) => d.qualifiedName);
      expect(names, isNot(contains('Faucet.drip')));
      expect(names, isNot(contains('Tap.drip')));
    });

    test('couples an override that lives in another file', () async {
      final result = await runOverrides();
      final valve = finding(result, 'Valve');
      expect(valve.removalBlocked, isFalse);
      expect(
        overridesOf(valve).single.filePath,
        'lib/scenarios/overrides_impl.dart',
      );
      expect(findByQualified(result, 'Valve.close'), isNull);
    });

    test('keeps a member whose override is in an unscanned file', () async {
      final close = finding(
        await runOverrides(withImplFile: false),
        'Valve.close',
      );
      expect(close.removalBlocked, isTrue);
      expect(close.coupledRemovals, isEmpty);
      expect(close.hint, contains('overridden'));
    });

    test('couples an override declared as a plain field', () async {
      final gauge = finding(await runOverrides(), 'Gauge');
      expect(gauge.removalBlocked, isFalse);
      expect(overridesOf(gauge).single.kind, SymbolKind.field);
    });

    test('keeps a member whose override is a declaring parameter', () async {
      final rating = finding(await runOverrides(), 'Rated.rating');
      expect(rating.removalBlocked, isTrue);
      expect(rating.coupledRemovals, isEmpty);
    });

    test('couples an override sharing a field statement', () async {
      // `final int left = 1, right = 2;`: each variable is coupled as a field,
      // and since both go, the cut is the whole statement.
      final result = await runOverrides();
      final paired = finding(result, 'Paired');
      expect(paired.removalBlocked, isFalse);
      expect(overridesOf(paired).map((r) => r.kind), [
        SymbolKind.field,
        SymbolKind.field,
      ]);
      // Both are overrides, including the one with no annotation of its own.
      final names = result.unused.map((d) => d.qualifiedName).toSet();
      expect(names, isNot(contains('Pair.left')));
      expect(names, isNot(contains('Pair.right')));
    });

    test(
      'couples one declarator and keeps the rest of the statement',
      () async {
        // Only `dead` implements a dead member, so the statement survives.
        final result = await runOverrides();
        final dead = finding(result, 'Halved.dead');
        expect(dead.removalBlocked, isFalse);
        expect(dead.coupledRemovals.single.kind, SymbolKind.field);
        final names = result.unused.map((d) => d.qualifiedName).toSet();
        expect(names, isNot(contains('Halved.live')));
        expect(names, isNot(contains('Mixed.live')));
      },
    );

    test('never reports a member called through the interface', () async {
      final names = (await runOverrides()).unused
          .map((d) => d.qualifiedName)
          .toSet();
      expect(names, isNot(contains('Pump.start')));
      expect(names, isNot(contains('Piston.start')));
    });

    test('couples the override of a dead method in the default run', () async {
      // `Dog.sound` overrides the dead `Animal.sound`; `--remove` takes both.
      final sound = finding(await runFinder(), 'Animal.sound');
      expect(sound.removalBlocked, isFalse);
      expect(sound.coupledRemovals, hasLength(1));
    });
  });

  group('unused union members (opt-in --also union-members)', () {
    // Scan only the union fixture; cross-file references (the live member
    // constructed in bin/app.dart) still resolve, since the analysis server
    // analyzes the whole package regardless of the candidate filter.
    Future<FinderResult> runUnions({required bool flag}) => Ciach(
      .new(
        rootPath: fixturePath,
        unusedUnionMembers: flag,
        includeGlobs: const ['lib/scenarios/unions.dart'],
      ),
    ).run();

    UnusedDeclaration? findByName(FinderResult result, String name) =>
        result.unused.firstWhereOrNull((decl) => decl.name == name);

    test(
      'flag ON: a member matched only by a switch-statement case is '
      'reported but report-only (removal blocked, no coupled arms)',
      () async {
        final result = await runUnions(flag: true);
        final decl = findByName(result, 'StatementOnlySignal');
        expect(decl, isNotNull, reason: 'should be flagged dead');
        expect(decl!.kind, SymbolKind.class$);
        // Report-only: the class is surfaced so a human sees it is never
        // constructed, but `--remove` must not delete it or touch its arm.
        expect(decl.removalBlocked, isTrue);
        expect(decl.coupledRemovals, isEmpty);
      },
    );

    test(
      'flag ON: a member matched only by a switch-expression arm is '
      'reported but report-only (removal blocked, no coupled arms)',
      () async {
        final result = await runUnions(flag: true);
        final decl = findByName(result, 'ExpressionOnlySignal');
        expect(decl, isNotNull);
        expect(decl!.removalBlocked, isTrue);
        expect(decl.coupledRemovals, isEmpty);
      },
    );

    test(
      'flag ON: a member matched only by an if-case is reported but report-only (removal blocked, no coupled arms)',
      () async {
        final result = await runUnions(flag: true);
        final decl = findByName(result, 'IfCaseOnlySignal');
        expect(decl, isNotNull, reason: 'still reported as dead');
        expect(decl!.removalBlocked, isTrue);
        // Nothing is coupled: `--also union-members` never removes arms.
        expect(decl.coupledRemovals, isEmpty);
        // The class stays, so its unused getter is reported on its own.
        expect(findByName(result, 'strength')?.removalBlocked, isFalse);
      },
    );

    test(
      'flag ON: a member that is also constructed is never flagged, nor is the sealed supertype',
      () async {
        final names = (await runUnions(
          flag: true,
        )).unused.map((d) => d.qualifiedName).toSet();
        // LiveSignal has a real, non-pattern reference (construction) -> alive.
        expect(names, isNot(contains('LiveSignal')));
        // Signal appears as a parameter/scrutinee type -> a real use.
        expect(names, isNot(contains('Signal')));
      },
    );

    test(
      'flag OFF: every pattern-matched member counts as used (Phase 1 behavior is unchanged)',
      () async {
        final names = (await runUnions(
          flag: false,
        )).unused.map((d) => d.qualifiedName).toSet();
        expect(names, isNot(contains('StatementOnlySignal')));
        expect(names, isNot(contains('ExpressionOnlySignal')));
        expect(names, isNot(contains('IfCaseOnlySignal')));
        expect(names, isNot(contains('LiveSignal')));
        expect(names, isNot(contains('Signal')));
      },
    );
  });

  test('a reference from inside its own span keeps nothing alive', () async {
    // `_countdown` and `Walker._depth` only call themselves, and `Chain` is
    // named only by its own field, which is removed with it. `factorial` and
    // `Walker._step` call themselves as well, but something else calls them,
    // so they stay.
    expect(
      await findUnused(
        include: ['lib/scenarios/self_references.dart'],
        exclude: const [],
      ),
      {'_countdown', 'Walker._depth', 'Chain'},
    );
  });

  group('doc-only types', () {
    const fixture = ['lib/scenarios/doc_only_types.dart'];

    Set<(String, bool, String?)> findings(FinderResult result) => {
      for (final d in result.unused)
        (d.qualifiedName, d.removalBlocked, d.hint),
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
          expect(result.docOnly.map((d) => d.qualifiedName).toSet(), {
            'Bare',
            'Tinted',
          });
          expect(findings(result), {
            ('SafeInset', true, Verdict.docOnlyTypeHint),
            ('Hue', true, Verdict.docOnlyTypeHint),
            ('Padded', true, Verdict.docOnlyTypeHint),
            ('Shade.tint', true, Verdict.overriddenHint),
          });
        },
      );
    }

    test('--remove keeps a doc-only type and its members', () async {
      final copy = Directory.systemTemp.createTempSync('ciach_doc_only_');
      addTearDown(() => copy.deleteSync(recursive: true));
      copyTree(.new(fixturePath), copy);
      final file = File(p.join(copy.path, fixture.single));
      final before = file.readAsStringSync();

      final result = await Ciach(
        .new(rootPath: copy.path, includeGlobs: fixture),
      ).run();
      expect(result.unused, isNotEmpty);
      removeDeclarations(result.unused, copy.path);

      expect(file.readAsStringSync(), before);
    });
  });

  group('remove-safety guards', () {
    // Scan only the guard fixture; its declarations are self-contained (kept
    // alive by in-file type references), so no cross-file setup is needed.
    Future<FinderResult> runGuards() =>
        runFinder(include: ['lib/scenarios/guards.dart'], exclude: const []);

    test(
      'a used enum whose values are all unused is reported once, as report-only',
      () async {
        final result = await runGuards();
        // No value is named and `.values` is never read, but the enum itself is
        // used, so removing the values would leave `enum EmptyableStatus {}`.
        // An enum whose `.values` is read counts as used instead; the group
        // about `.values` below tests that.
        expect(
          [
            for (final d in result.unused)
              if (d.qualifiedName.startsWith('EmptyableStatus'))
                (d.qualifiedName, d.kind, d.removalBlocked, d.hint),
          ],
          [
            (
              'EmptyableStatus',
              SymbolKind.enum$,
              true,
              'none of its values are used, and an enum needs at least one value',
            ),
          ],
        );
      },
    );

    test(
      'the sole constructor of a live class with final fields is reported but removal-blocked',
      () async {
        final result = await runGuards();
        final decl = findByQualified(result, 'LabeledBox.new');
        expect(decl, isNotNull, reason: 'the dead constructor is still a find');
        expect(decl!.kind, SymbolKind.constructor);
        // Removing it would strand the `final label` field, so block removal.
        expect(decl.removalBlocked, isTrue);
      },
    );

    test(
      'a super-forwarding sole constructor is reported but removal-blocked',
      () async {
        final result = await runGuards();
        final decl = findByQualified(result, 'ForwardingChild.new');
        expect(decl, isNotNull);
        expect(decl!.kind, SymbolKind.constructor);
        // Removing it would leave an implicit default constructor calling a
        // non-existent zero-arg `super()`, so block removal.
        expect(decl.removalBlocked, isTrue);
      },
    );

    test(
      'a safe sole-constructor removal (no final fields, no super forwarding) is reported and NOT blocked',
      () async {
        final result = await runGuards();
        final decl = findByQualified(result, 'MutableBag.new');
        expect(decl, isNotNull, reason: 'still a real unused finding');
        // Nothing to strand and no super to break: safe to auto-remove.
        expect(
          decl!.removalBlocked,
          isFalse,
          reason: 'no final fields and no super forwarding',
        );
      },
    );
  });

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
        final messages = <String>[];
        final logging = Logger.root.onRecord
            .where((r) => r.loggerName == 'ciach.finder')
            .listen((r) => messages.add(r.message));
        addTearDown(logging.cancel);
        final result = await runFinder(
          include: fixture,
          exclude: const [],
          transitive: true,
        );
        expect(messages, isNot(contains(startsWith('Stopping after'))));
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

  group('an unnamed extension and its members', () {
    const fixture = ['lib/scenarios/unnamed_extensions.dart'];
    const unused = [
      'sextupled',
      'isSmall',
      'ignored',
      'seven',
      'third',
      'extension on String',
    ];

    test('are reported as private', () async {
      final result = await runFinder(include: fixture, exclude: const []);
      expect(
        [for (final d in result.unused) (d.qualifiedName, d.isPrivate)],
        [for (final name in unused) (name, true)],
      );
    });

    test('are reported with `--no-public`', () async {
      final result = await runFinder(
        includePublic: false,
        include: fixture,
        exclude: const [],
      );
      expect(result.unused.map((d) => d.qualifiedName), unused);
    });

    test('are reported in a library of an exported package', () async {
      final result = await runFinder(
        exportedPackages: const ['**'],
        include: fixture,
        exclude: const [],
      );
      expect(result.unused.map((d) => d.qualifiedName), unused);
    });
  });

  const extensionFixture = [
    'lib/scenarios/extensions_emptied.dart',
    'lib/scenarios/extensions_emptied_uses.dart',
  ];

  group('dead extensions', () {
    Future<FinderResult> runExtensions() =>
        runFinder(include: extensionFixture, exclude: const []);

    Future<Set<String>> byKind(SymbolKind kind) async => (await runFinder(
      include: extensionFixture,
      exclude: const [],
      kinds: {kind},
    )).unused.map((d) => d.qualifiedName).toSet();

    test("reports exactly the fixture's dead declarations", () async {
      final result = await runExtensions();
      expect(result.unused.map((d) => d.qualifiedName).toSet(), {
        'DeadHelpers',
        'LiveHelpers.stale',
        'extension on String',
        'ShownHelpers.shownButUnused',
        'Hollow',
        'extension on List<T>',
        'extension on T',
        'DeadMeters',
        'SelfMeters',
        'useEmptiedExtensions',
      });
    });

    test(
      'an extension whose every member is dead is reported as the extension, not its members',
      () async {
        final result = await runExtensions();
        final decl = findByQualified(result, 'DeadHelpers');
        expect(decl, isNotNull, reason: 'nothing calls either member');
        expect(decl!.kind, SymbolKind.namespace);
        expect(decl.kind.label, 'extension');
        expect(decl.removalBlocked, isFalse);
        expect(findByQualified(result, 'DeadHelpers.first'), isNull);
        expect(findByQualified(result, 'DeadHelpers.second'), isNull);
      },
    );

    test(
      'an extension with a live member is never reported, even though nothing names it',
      () async {
        final result = await runExtensions();
        expect(findByQualified(result, 'LiveHelpers'), isNull);
        final stale = findByQualified(result, 'LiveHelpers.stale');
        expect(stale, isNotNull);
        expect(stale!.kind, SymbolKind.method);
      },
    );

    test(
      'an unnamed extension is reported whole as `extension on <type>`, its members unqualified',
      () async {
        final result = await runExtensions();
        final decl = findByQualified(result, 'extension on String');
        expect(decl, isNotNull);
        expect(decl!.kind, SymbolKind.namespace);
        expect(decl.column, 1);
        expect(findByQualified(result, 'shoutedOnce'), isNull);
        expect(
          findByQualified(result, 'extension on String.shoutedOnce'),
          isNull,
        );
      },
    );

    test(
      'an extension named in a `show` stays; only its dead member is reported',
      () async {
        final result = await runExtensions();
        expect(findByQualified(result, 'ShownHelpers'), isNull);
        expect(
          findByQualified(result, 'ShownHelpers.shownButUnused'),
          isNotNull,
        );
      },
    );

    test('an extension with no members and no references is dead', () async {
      final result = await runExtensions();
      expect(findByQualified(result, 'Hollow'), isNotNull);
    });

    test(
      'an unnamed extension is found when its type parameters stand where a name would',
      () async {
        final result = await runExtensions();
        for (final qualified in const [
          'extension on List<T>',
          'extension on T',
        ]) {
          final decl = findByQualified(result, qualified);
          expect(decl, isNotNull, reason: '$qualified is dead');
          expect(decl!.kind, SymbolKind.namespace);
          expect(decl.column, 1);
        }
        // Reported whole, so the members are not findings of their own.
        expect(findByQualified(result, 'firstOrNothing'), isNull);
        expect(findByQualified(result, 'deadNested'), isNull);
      },
    );

    test(
      'an extension type that nothing names is reported without its members, like an unused class',
      () async {
        final result = await runExtensions();
        final decl = findByQualified(result, 'DeadMeters');
        expect(decl, isNotNull);
        expect(decl!.kind, SymbolKind.struct);
        expect(decl.kind.label, 'extension type');
        expect(decl.removalBlocked, isFalse);
        expect(findByQualified(result, 'DeadMeters.scaled'), isNull);
      },
    );

    test(
      'an extension type referenced only from its own body is dead',
      () async {
        final result = await runExtensions();
        expect(findByQualified(result, 'SelfMeters'), isNotNull);
      },
    );

    test('an extension type named as a type is never reported', () async {
      final result = await runExtensions();
      expect(findByQualified(result, 'Meters'), isNull);
    });

    test(
      '`-k extension-type` selects the extension types on their own, which `-k extension` does not',
      () async {
        expect(await byKind(.struct), {'DeadMeters', 'SelfMeters'});
        expect(
          await byKind(.namespace),
          isNot(contains(anyOf('DeadMeters', 'SelfMeters'))),
        );
      },
    );

    test(
      '`-k extension` alone keeps an extension whose members were never checked, reporting only a member-less one',
      () async {
        // Unchecked members can't be proven dead; `Hollow` has none.
        expect(await byKind(.namespace), {'Hollow'});
      },
    );

    test(
      'without extension candidates (`-k method`) the members are reported on their own',
      () async {
        final result = await runFinder(
          include: extensionFixture,
          exclude: const [],
          kinds: const {.method},
        );
        expect(result.unused.map((d) => d.qualifiedName).toSet(), {
          'DeadHelpers.first',
          'DeadHelpers.second',
          'LiveHelpers.stale',
          'shoutedOnce',
          'shoutedTwice',
          'ShownHelpers.shownButUnused',
        });
      },
    );
  });

  group('classes and mixins used only in clauses', () {
    const fixture = ['lib/scenarios/clause_only.dart'];

    test("reports exactly the fixture's dead declarations", () async {
      final result = await runFinder(include: fixture, exclude: const []);
      expect(result.unused.map((d) => (d.qualifiedName, d.hint)).toSet(), {
        ('Painter', Verdict.namedOnlyInClausesHint),
        ('Drawable', Verdict.namedOnlyInClausesHint),
        ('Plain', Verdict.namedOnlyInClausesHint),
        ('Checked.check', null),
        ('Primed.prime', null),
        ('Frame.frame', null),
        ('Holder', Verdict.namedOnlyInClausesHint),
        ('Sketch', Verdict.namedOnlyInClausesHint),
        ('Glazed', Verdict.namedOnlyInClausesHint),
        ('Lacquer.lacquer', null),
        ('useClauses', null),
      });
    });

    test(
      '--remove removes them and their clause entries and keeps the rest',
      () async {
        final copy = Directory.systemTemp.createTempSync('ciach_clauses_');
        addTearDown(() => copy.deleteSync(recursive: true));
        copyTree(.new(fixturePath), copy);
        final result = await Ciach(
          .new(
            rootPath: copy.path,
            includeGlobs: fixture,
            // With transitive reporting nothing in the fixture survives; the
            // test below covers that.
            transitive: false,
          ),
        ).run();

        removeDeclarations(result.unused, copy.path);

        final source = File(
          p.join(copy.path, fixture.single),
        ).readAsStringSync();
        expect(source, contains('class Canvas {\n}\n'));
        expect(source, contains('class Easel extends Object with Tidy {}\n'));
        expect(source, contains('class Checker with Checked {}\n'));
        expect(source, contains('class Held {}\n'));
        expect(source, contains('class Brushed with Primed, Brush {}\n'));
        expect(source, contains('class Sketched(final int size);\n'));
        expect(source, contains('class Varnished = Object with Varnish;\n'));
        expect(source, contains('class Lacquered = Object with Lacquer;\n'));
        expect(source, isNot(contains('Painter')));
        expect(source, isNot(contains('Drawable')));
        expect(source, isNot(contains('Plain')));
        expect(source, isNot(contains('Holder')));
        expect(source, isNot(contains('Sketch ')));
        expect(source, isNot(contains('Glazed')));
        expect(result.emptiedContainers.map((c) => c.name), [
          'Checked',
          'Frame',
          'Lacquer',
          'Primed',
        ]);
      },
    );

    test(
      'with --transitive, removes a type that only their headers use, without reaching the round limit',
      () async {
        const fixture = ['lib/scenarios/clause_only_transitive.dart'];
        final messages = <String>[];
        final logging = Logger.root.onRecord
            .where((r) => r.loggerName == 'ciach.finder')
            .listen((r) => messages.add(r.message));
        addTearDown(logging.cancel);
        final copy = Directory.systemTemp.createTempSync('ciach_clauses_');
        addTearDown(() => copy.deleteSync(recursive: true));
        copyTree(.new(fixturePath), copy);
        Future<FinderResult> run({required bool transitive}) => Ciach(
          .new(
            rootPath: copy.path,
            includeGlobs: fixture,
            transitive: transitive,
          ),
        ).run();
        Set<(String, String?, String)> findings(FinderResult result) => {
          for (final d in result.unused)
            (
              d.qualifiedName,
              d.hint,
              d.onlyReferencedFrom.map((r) => r.qualifiedName).join(', '),
            ),
        };
        const painter = ('Painter', Verdict.namedOnlyInClausesHint, '');
        const labeled = ('Labeled', Verdict.namedOnlyInClausesHint, '');
        const bordered = ('Bordered', Verdict.namedOnlyInClausesHint, '');

        expect(findings(await run(transitive: false)), {
          painter,
          labeled,
          bordered,
        });
        final result = await run(transitive: true);
        expect(findings(result), {
          ('Shape', null, 'Painter'),
          painter,
          ('Label', null, 'Labeled'),
          labeled,
          ('Border', null, 'Bordered'),
          bordered,
        });
        expect(messages, isNot(contains(startsWith('Stopping after'))));

        removeDeclarations(result.unused, copy.path);

        final source = File(
          p.join(copy.path, fixture.single),
        ).readAsStringSync();
        expect(source, contains('class Tile {}\n'));
        expect(source, isNot(contains('Shape')));
        expect(source, isNot(contains('Painter')));
        expect(source, isNot(contains('Label')));
        expect(source, isNot(contains('Border')));
      },
    );
  });

  group('enum `.values` detection fix', () {
    // Scan only the enum-`.values` fixture (enums kept alive by in-file refs).
    Future<FinderResult> runEnumValues() => runFinder(
      include: ['lib/scenarios/enum_values.dart'],
      exclude: const [],
    );

    test(
      'enum values reached only via qualified `EnumName.values` iteration are never flagged',
      () async {
        final names = (await runEnumValues()).unused
            .map((d) => d.qualifiedName)
            .toSet();
        // All three values are reachable through `IterableColor.values`.
        expect(names, isNot(contains('IterableColor.red')));
        expect(names, isNot(contains('IterableColor.green')));
        expect(names, isNot(contains('IterableColor.blue')));
        // The enum type itself is used (via `.values`) and never flagged.
        expect(names, isNot(contains('IterableColor')));
      },
    );

    test(
      'enum values reached via the implicit (bare) `values` getter inside the enum body are never flagged',
      () async {
        final result = await runEnumValues();
        final names = result.unused.map((d) => d.qualifiedName).toSet();
        expect(names, isNot(contains('SelfIteratingUnit.first')));
        expect(names, isNot(contains('SelfIteratingUnit.second')));
        // The values are genuinely absent from the report, not merely present.
        final ofEnum = result.unused
            .where((d) => d.container == 'SelfIteratingUnit' && d.isEnumValue)
            .toList();
        expect(ofEnum, isEmpty);
      },
    );
  });

  group('freezed union deserialization-only arms', () {
    // Whole-package analysis still resolves the cross-file `Base.fromJson` use.
    Future<Set<String>> runFreezedUnions() async {
      final result = await runFinder(
        include: const ['lib/scenarios/freezed_unions.dart'],
        exclude: const [],
      );
      return result.unused.map((d) => d.qualifiedName).toSet();
    }

    test('a redirecting-factory arm of a @Freezed union with a referenced '
        'fromJson is treated as used (was a false positive)', () async {
      final names = await runFreezedUnions();
      // Built only by the generated fromJson, never hand-called.
      expect(names, isNot(contains('Base.contestEvent')));
      expect(names, isNot(contains('Base.matchEvent')));
    });

    test('arms of a @freezed union with NO fromJson stay flagged', () async {
      final names = await runFreezedUnions();
      // `Standalone` is never deserialized, so its arms are genuinely dead.
      expect(names, contains('Standalone.left'));
      expect(names, contains('Standalone.right'));
    });

    test(
      'a redirecting factory on a NON-annotated class stays flagged',
      () async {
        final names = await runFreezedUnions();
        // The fix only exempts `@freezed`/`@Freezed` unions.
        expect(names, contains('Plain.make'));
      },
    );

    test(
      'a never-dispatched arm of a deserialized union is also suppressed '
      '(documented over-suppression: indistinguishable from a live arm)',
      () async {
        final names = await runFreezedUnions();
        // Genuinely dead, but statically indistinguishable from a live deser-only arm.
        expect(names, isNot(contains('Base.deadArm')));
      },
    );
  });

  group('toJson/fromJson serialization hooks', () {
    // Whole-package analysis still resolves the cross-file uses from bin/app.dart.
    Future<Set<String>> runSerialization({bool reportToJson = false}) async {
      final result = await Ciach(
        .new(
          rootPath: fixturePath,
          includeGlobs: const ['lib/scenarios/serialization.dart'],
          reportToJson: reportToJson,
        ),
      ).run();
      return result.unused.map((d) => d.qualifiedName).toSet();
    }

    test(
      'a toJson() is exempt by convention, for any class, annotated or not — jsonEncode can call it invisibly',
      () async {
        final names = await runSerialization();
        expect(names, isNot(contains('Plain.toJson')));
        expect(names, isNot(contains('Profile.toJson')));
      },
    );

    test('a toJson() returning a non-Map JSON value — a List or a primitive — '
        'is exempt too, since those are valid json values', () async {
      final names = await runSerialization();
      expect(names, isNot(contains('Listy.toJson')));
      expect(names, isNot(contains('Stringy.toJson')));
    });

    test('a toJson() returning an unrelated domain type is not a JSON hook, so '
        'an unused one stays flagged even without the flag', () async {
      expect(await runSerialization(), contains('Domainy.toJson'));
    });

    test(
      'an unused fromJson is still reported, even on an annotated type',
      () async {
        final names = await runSerialization();
        expect(names, contains('Plain.fromJson'));
        expect(names, contains('Profile.fromJson'));
        expect(names, contains('Point.fromJson'));
      },
    );

    test(
      'a toJson with a visible `.toJson()` caller is never flagged',
      () async {
        expect(await runSerialization(), isNot(contains('Visible.toJson')));
        expect(
          await runSerialization(reportToJson: true),
          isNot(contains('Visible.toJson')),
        );
      },
    );

    test('--also tojson re-enables reporting a dead toJson', () async {
      final names = await runSerialization(reportToJson: true);
      expect(names, contains('Plain.toJson'));
      expect(names, contains('Profile.toJson'));
      // The non-Map JSON-value hooks re-appear under the flag as well.
      expect(names, contains('Listy.toJson'));
      expect(names, contains('Stringy.toJson'));
      // fromJson reporting is independent of the toJson flag.
      expect(names, contains('Plain.fromJson'));
    });
  });

  group('cross-library reference recovery', () {
    // The consumer file must be scanned too, or the recovery can't see the
    // usage sites the reference index misses.
    Future<FinderResult> runXrefResult() => runFinder(
      include: const [
        'lib/scenarios/xref_shapes.dart',
        'lib/scenarios/xref_event.dart',
        'lib/scenarios/xref_analytics.dart',
        'lib/scenarios/xref_uses.dart',
        'lib/scenarios/xref_surface.dart',
      ],
      exclude: const [],
    );

    Future<Set<String>> runXref() async =>
        (await runXrefResult()).unused.map((d) => d.qualifiedName).toSet();

    test(
      'a getter/field used only by a cross-file object pattern is not flagged',
      () async {
        final names = await runXref();
        expect(names, isNot(contains('XrefLoadedState.hasActive')));
        expect(names, isNot(contains('XrefLoadedState.ready')));
      },
    );

    test(
      'a same-file object-pattern reference still keeps a getter alive',
      () async {
        expect(await runXref(), isNot(contains('XrefLoadedState.localFlag')));
      },
    );

    test(
      'an enum value used only via a cross-library dot-shorthand is not flagged',
      () async {
        expect(await runXref(), isNot(contains('XrefEvent.signOut')));
      },
    );

    test(
      'a member used only through an override from a file that does not import it is not flagged',
      () async {
        final result = await runXrefResult();
        final names = result.unused.map((d) => d.qualifiedName).toSet();
        expect(names, isNot(contains('XrefSurface.glossy')));
        expect(names, contains('XrefSurface.matte'));
        expect(
          result.recoveredReferences
              .where((w) => w.qualifiedName == 'XrefSurface.glossy')
              .map((w) => p.basename(w.usageFilePath)),
          _serverMissesReferences ? ['xref_uses.dart'] : isEmpty,
        );
      },
    );

    test('a normally-referenced enum value is not flagged', () async {
      expect(await runXref(), isNot(contains('XrefEvent.signIn')));
    });

    test(
      'genuinely-dead members are still flagged — the recovery did not blind the detector',
      () async {
        final names = await runXref();
        expect(names, contains('XrefLoadedState.deadShapeGetter'));
        expect(names, contains('XrefEvent.deadEvent'));
      },
    );

    test(
      'each recovered reference is surfaced as a warning; normal and genuinely-dead declarations are not',
      () async {
        final result = await runXrefResult();
        final warned = result.recoveredReferences
            .map((w) => w.qualifiedName)
            .toSet();
        // Confirmed used by the secondary check.
        expect(
          warned,
          containsAll([
            'XrefLoadedState.hasActive',
            'XrefLoadedState.ready',
            'XrefEvent.signOut',
          ]),
        );
        // Normally referenced -> not recovered, no warning.
        expect(warned, isNot(contains('XrefEvent.signIn')));
        expect(warned, isNot(contains('XrefLoadedState.localFlag')));
        // Genuinely dead -> stays a finding, not a warning.
        expect(warned, isNot(contains('XrefLoadedState.deadShapeGetter')));
        expect(warned, isNot(contains('XrefEvent.deadEvent')));
        // The warning carries the confirmed usage location and the hedge.
        final signOut = result.recoveredReferences.firstWhere(
          (w) => w.qualifiedName == 'XrefEvent.signOut',
        );
        expect(signOut.usageFilePath, endsWith('xref_uses.dart'));
        expect(signOut.message, contains('likely a Dart SDK find-references'));
      },
      skip: _serverMissesReferences
          ? false
          : 'The analysis server of this SDK finds these references.',
    );
  });

  test(
    'transitive: a recovered member with a dead and a live use stays used',
    () async {
      final result = await runFinder(
        include: const [
          'lib/scenarios/xref_shapes.dart',
          'lib/scenarios/xref_surface.dart',
          'lib/scenarios/xref_dead_cycles.dart',
        ],
        exclude: const [],
        transitive: true,
      );
      final names = result.unused.map((d) => d.qualifiedName).toSet();
      expect(names, contains('_deadReady'));
      expect(names, isNot(contains('XrefLoadedState.ready')));
      expect(names, isNot(contains('liveReady')));
    },
  );

  test('a top-level getter named in a show combinator is used', () async {
    final result = await runFinder(
      include: const ['lib/scenarios/show_combinator*.dart'],
      exclude: const [],
    );
    final unused = result.unused.map((d) => d.qualifiedName).toSet();
    final recovered = result.recoveredReferences
        .map((w) => w.qualifiedName)
        .toSet();

    expect(unused, contains('deadUnshownGetter'));
    expect(unused, isNot(contains('liveShownGetter')));
    expect(
      recovered,
      _serverMissesReferences ? contains('liveShownGetter') : isEmpty,
    );
  });

  group('conditional imports', () {
    Set<String> unusedIn(FinderResult result) => {
      for (final d in result.unused)
        if (d.filePath != 'lib/scenarios/conditional/conditional_uses.dart')
          '${p.basename(d.filePath)}:${d.qualifiedName}',
    };

    test('namesakes in the variants share their references', () async {
      final result = await runFinder(
        include: const ['lib/scenarios/conditional/**'],
        exclude: const [],
      );

      expect(unusedIn(result), {
        'platform_io.dart:conditionalDeadOnBoth',
        'platform_web.dart:conditionalDeadOnBoth',
        'platform_web.dart:conditionalWebOnly',
        'platform_web.dart:ConditionalPlatform._unusedWebOnly',
        'platform_web.dart:extension on String',
        'unrelated.dart:conditionalIsWeb',
        'web_label.dart:deadWebLabel',
      });
    });

    test('a declaration whose namesake is not read is not checked', () async {
      final result = await runFinder(
        include: const [
          'lib/scenarios/conditional/platform_web.dart',
          'lib/scenarios/conditional/web_label.dart',
        ],
        exclude: const [],
      );

      expect(unusedIn(result), {
        'platform_web.dart:ConditionalPlatform._unusedWebOnly',
        'platform_web.dart:extension on String',
        'web_label.dart:deadWebLabel',
      });
    });
  });

  group('same-simple-name collision recovery', () {
    // Two members share the simple name `status`: one used only from another
    // file (must be recovered) and one never used (must stay flagged). Guards
    // the definition position-matching that tells them apart.
    Future<FinderResult> runCollision() => runFinder(
      include: const [
        'lib/scenarios/xref_collision.dart',
        'lib/scenarios/xref_collision_uses.dart',
      ],
      exclude: const [],
    );

    test(
      'recovers the used member and still flags the dead namesake',
      () async {
        final result = await runCollision();
        final unused = result.unused.map((d) => d.qualifiedName).toSet();
        final warned = result.recoveredReferences
            .map((w) => w.qualifiedName)
            .toSet();
        // The genuinely-dead namesake is still reported.
        expect(unused, contains('DeadState.status'));
        // The used-only-cross-file namesake is recovered, not reported.
        expect(unused, isNot(contains('LiveState.status')));
        expect(
          warned,
          _serverMissesReferences ? {'LiveState.status'} : isEmpty,
        );
      },
    );
  });

  group('dot-shorthand references', () {
    // Each declaration below is reached from lib/dot_shorthand_uses.dart only
    // through a `.name` shorthand, one per context Dart allows a shorthand in,
    // so a context the reference search cannot see surfaces as exactly one
    // finding here.
    const shorthandReached = {
      // Argument positions.
      'Weight.positional',
      'Weight.named',
      // Initializers, returns, and yields.
      'Weight.variableInit',
      'Weight.fieldInit',
      'Weight.arrowReturn',
      'Weight.blockReturn',
      'Weight.asyncReturn',
      'Weight.yielded',
      // Collection, record, and map literals.
      'Weight.listElement',
      'Weight.setElement',
      'Weight.mapKey',
      'Weight.mapValue',
      'Weight.recordField',
      // Patterns.
      'Weight.switchCase',
      'Weight.switchArm',
      'Weight.ifCase',
      'Palette.patternField',
      // Operators and conditionals.
      'Weight.equality',
      'Weight.ternaryThen',
      'Weight.ternaryElse',
      'Weight.ifNull',
      // Constant contexts.
      'Weight.paramDefault',
      'Weight.constArg',
      'Weight.annotationArg',
      // Assignment, and a context type from an inferred type argument.
      'Weight.assignment',
      'Weight.typeArgument',
      // A shorthand inside the declaring library.
      'Weight.sameFile',
      // Shorthand heads other than an enum value: constructors, statics on a
      // class and on an enum, a generic static, nesting, and trailing
      // selectors.
      'Palette.new',
      'Palette.of',
      'Palette.constField',
      'Palette.getter',
      'Palette.parse',
      'Palette.blend',
      'Palette.nestedFirst',
      'Palette.nestedSecond',
      'Palette.chainSeed',
      'Palette.cascadeSeed',
      'Palette.tinted',
      'Tier.standard',
      'Box.filled',
      // Nested constructor shorthands: the three unnamed heads of a
      // `.new(.new(.new(…)))` chain, outermost first, and a named constructor
      // nested in a static-method shorthand.
      'Layer.new',
      'Depth.new',
      'Tint.new',
      'Tint.step',
    };

    Future<FinderResult> runShorthandsResult() => runFinder(
      include: const [
        'lib/scenarios/dot_shorthands.dart',
        'lib/scenarios/dot_shorthand_uses.dart',
      ],
      exclude: const [],
    );

    Future<Set<String>> runShorthands() async => (await runShorthandsResult())
        .unused
        .map((d) => d.qualifiedName)
        .toSet();

    test(
      'no declaration reached only through a dot shorthand is reported, in any context a shorthand is allowed in',
      () async {
        final result = await runShorthandsResult();
        // Doc-only counts as a miss too: a shorthand the reference search cannot
        // see must not be papered over by a dartdoc mention.
        final reported = {
          for (final d in [...result.unused, ...result.docOnly])
            d.qualifiedName,
        };
        // Compared as a set so a failure lists exactly which shorthand context
        // went unseen.
        expect(reported.intersection(shorthandReached), isEmpty);
      },
    );

    test(
      'the shorthand fixture reports exactly its dead controls — the detection is real, not a blanket exemption',
      () async {
        expect(await runShorthands(), {
          // Same shapes as the shorthand-reached declarations above, but no
          // shorthand (and no other reference) reaches them.
          'Weight.deadWeight',
          'Tier.deadStandard',
          'Palette.deadCtor',
          'Palette.deadGetter',
          'Palette.deadParse',
          'Box.deadFilled',
          // Constructing a class through one shorthand does not exempt its other
          // constructors…
          'Tint.deadTint',
          // …and an unnamed constructor no shorthand ever reaches is still
          // reported, even though `.new` sites are now probed by name.
          'DeadLayer.new',
          // The fixture's own entry point, which nothing calls.
          'exerciseDotShorthands',
        });
      },
    );
  });

  group('entry points', () {
    Future<FinderResult> runEntryPoints({
      List<EntryPoint> entryPoints = const [],
    }) => runFinder(
      include: [
        'lib/scenarios/entry_points.dart',
        'lib/scenarios/entry_points/**',
        'test/**',
      ],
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
      Future<Set<String>> parked(String rule) async => {
        for (final d in located(
          await runEntryPoints(entryPoints: [.fromConfig(rule)]),
        ))
          if (d.startsWith('lib/scenarios/entry_points.dart:Parked.')) d,
      };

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
      await runEntryPoints(
        entryPoints: [
          .fromConfig('bootstrap'),
          .fromConfig('Plugin.registerWith'),
          .fromConfig('ParkedCard'),
        ],
      );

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

  test('test and test-group calls are not declarations', () async {
    final result = await runFinder(
      include: const ['lib/scenarios/test_calls.dart'],
      exclude: const [],
    );
    expect(result.unused.map((d) => d.qualifiedName), [
      'deadLocalHelper',
      'deadNextToTests',
    ]);
    expect(result.docOnly, isEmpty);
  });

  group('primary constructors (Dart 3.13)', () {
    Future<FinderResult> runPrimary() => runFinder(
      include: ['lib/scenarios/primary_constructors.dart'],
      exclude: const [],
    );

    test("reports exactly the fixture's dead declarations", () async {
      final result = await runPrimary();
      expect(result.unused.map((d) => d.qualifiedName).toSet(), {
        'Suit.spades',
        'DeadPoint',
        'Registry.deadNamed',
        'Registry.deadFactory',
        'Registry.deadRedirect',
        'Registry.deadCounter',
        // Declaring parameters: positional, named, optional positional.
        'Endpoint.port',
        'Chip.badge',
        'Ranged.high',
        'Secret.seed',
        // The fixture's own entry points, called by nothing in the scan.
        'usePrimaryConstructors',
        'useSecretType',
      });
    });

    test("a primary constructor's body part is never a finding of its own", () {
      // The server reports `this : assert(…);` as a constructor named `this`.
      return expectLater(
        runPrimary().then((r) => r.unused.map((d) => d.qualifiedName)),
        completion(isNot(contains(anyOf('Delta.this', 'Delta.new')))),
      );
    });

    test(
      'a dead declaring parameter is reported but removal-blocked',
      () async {
        final result = await runPrimary();
        // A parameter group's own brackets must not be taken for the body.
        for (final qualified in const [
          'Endpoint.port',
          'Chip.badge',
          'Ranged.high',
        ]) {
          final decl = findByQualified(result, qualified);
          expect(decl, isNotNull, reason: 'nothing ever reads $qualified');
          expect(decl!.kind, SymbolKind.field);
          expect(decl.removalBlocked, isTrue);
          expect(decl.hint, contains('declaring parameter'));
        }
      },
    );

    test('a dead class takes its header declarations with it', () async {
      final result = await runPrimary();
      final decl = findByQualified(result, 'DeadPoint');
      expect(decl, isNotNull);
      expect(decl!.kind, SymbolKind.class$);
      expect(decl.removalBlocked, isFalse);
      for (final qualified in const ['DeadPoint.x', 'DeadPoint.y']) {
        expect(findByQualified(result, qualified), isNull);
      }
    });

    test('abbreviated `new`/`factory` constructors stay removable', () async {
      final result = await runPrimary();
      for (final qualified in const [
        'Registry.deadNamed',
        'Registry.deadFactory',
        'Registry.deadRedirect',
      ]) {
        final decl = findByQualified(result, qualified);
        expect(decl, isNotNull, reason: '$qualified is never invoked');
        expect(decl!.kind, SymbolKind.constructor);
        expect(
          decl.removalBlocked,
          isFalse,
          reason: '$qualified is a body member',
        );
      }
    });

    test('a primary constructor asked for on its own is report-only', () async {
      // Without class candidates to absorb it, a dead class's header
      // constructor is reported on its own.
      final result = await runFinder(
        include: ['lib/scenarios/primary_constructors.dart'],
        exclude: const [],
        kinds: const {.constructor},
      );
      final decl = findByQualified(result, 'DeadPoint.new');
      expect(decl, isNotNull, reason: '`DeadPoint` is never constructed');
      expect(decl!.removalBlocked, isTrue);
      expect(decl.hint, contains('primary constructor'));
      expect(findByQualified(result, 'Point.new'), isNull);
      // A query at the header resolves to the class, so `Secret._` inherits the
      // references of a class that is still used as a type.
      expect(findByQualified(result, 'Secret._'), isNull);
    });
  });

  group('annotation detection ignores comments', () {
    Future<Set<String>> runCommentAnnotations() async {
      final result = await runFinder(
        include: const ['lib/scenarios/comment_annotations.dart'],
        exclude: const [],
      );
      return result.unused.map((d) => d.qualifiedName).toSet();
    }

    test(
      'a doc comment mentioning @override does not skip the declaration',
      () {
        return expectLater(
          runCommentAnnotations(),
          completion(contains('deadOverrideInDoc')),
        );
      },
    );

    test('a trailing comment mentioning @override does not skip it', () {
      return expectLater(
        runCommentAnnotations(),
        completion(contains('deadOverrideTrailing')),
      );
    });

    test('a blank-separated comment mentioning @override does not skip it', () {
      return expectLater(
        runCommentAnnotations(),
        completion(contains('deadOverrideBlankSeparated')),
      );
    });

    test('a doc comment mentioning vm:entry-point does not skip it', () {
      return expectLater(
        runCommentAnnotations(),
        completion(contains('deadEntryPointInDoc')),
      );
    });

    test('a trailing comment mentioning vm:entry-point does not skip it', () {
      return expectLater(
        runCommentAnnotations(),
        completion(contains('deadEntryPointTrailing')),
      );
    });

    test(
      'a blank-separated comment mentioning vm:entry-point does not skip it',
      () {
        return expectLater(
          runCommentAnnotations(),
          completion(contains('deadEntryPointBlankSeparated')),
        );
      },
    );

    test(
      'a file-header block mentioning both literals does not skip the first declaration',
      () {
        return expectLater(
          runCommentAnnotations(),
          completion(contains('deadAfterHeaderBlock')),
        );
      },
    );

    test(
      'an unprefixed block-comment line mentioning @override does not skip it',
      () {
        return expectLater(
          runCommentAnnotations(),
          completion(contains('deadOverrideBareBlock')),
        );
      },
    );

    test(
      'an unprefixed block-comment line mentioning vm:entry-point does not skip it',
      () {
        return expectLater(
          runCommentAnnotations(),
          completion(contains('deadEntryPointBareBlock')),
        );
      },
    );

    test(
      'a real @pragma(vm:entry-point) is still skipped — the string literal survives comment-stripping',
      () async {
        final names = await runCommentAnnotations();
        expect(names, isNot(contains('liveByRealPragma')));
      },
    );
  });
}
