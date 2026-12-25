/*
 * AI-Provenance:
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/dart_analyze.dart';
import '../support/temp_package.dart';

/// The types that only clauses name, and that `--remove` keeps because a class
/// would lose a supertype that is still used.
void main() {
  /// Runs `--remove` on a package with a library for each of [sources], named
  /// by its key, checks that the code still has no errors or warnings, and
  /// returns the types that each library loses.
  Future<Map<String, Set<String>>> removedTypes(
    Map<String, String> sources, {
    bool transitive = true,
    bool unusedUnionMembers = false,
    Set<SymbolKind> kinds = FinderOptions.defaultKinds,
  }) async {
    final root = writeTempPackage('clause_types', {
      for (final MapEntry(key: name, value: source) in sources.entries)
        'lib/$name.dart': source,
    }).path;
    final unused = (await Ciach(
      .new(
        rootPath: root,
        transitive: transitive,
        unusedUnionMembers: unusedUnionMembers,
        kinds: kinds,
      ),
    ).run()).unused;

    removeDeclarations(unused, root);

    final analysis = await dartAnalyze(root);
    check(
      '${analysis.stdout}\n${analysis.stderr}',
    ).not(.it()..matchesPattern(RegExp('(?:error|warning) - ')));
    return {
      for (final name in sources.keys)
        name: {
          for (final finding in unused)
            if (p.url.basenameWithoutExtension(finding.filePath) == name &&
                finding.container == null &&
                !finding.removalBlocked)
              finding.name,
        },
    };
  }

  const base = 'abstract class Base { int go(); }';
  const body = '{ @override int go() => 1; }';
  const usesBase =
      'int run(Base base) => base.go(); void main() => print(run(A()));';

  const memberOfSupertype =
      '$base abstract class Mid implements Base {} '
      'abstract class A implements Mid {} class B extends A $body '
      'void main() { final A a = B(); print(a.go()); }';

  test('keeps a type that gives a class a supertype still in use', () async {
    final sources = {
      'implements_clause':
          '$base abstract class Mid implements Base {} class A implements Mid $body $usesBase',
      'extends_clause':
          '$base abstract class Mid extends Base {} class A implements Mid $body $usesBase',
      'with_clause':
          '$base mixin Mid implements Base {} class A with Mid $body $usesBase',
      'generic':
          'abstract class Base<T> { T go(); } '
          'abstract class Mid<T> implements Base<List<T>> {} '
          'class A implements Mid<int> { @override List<int> go() => [1]; } '
          'void run(Base<Object> base) => print(base.go()); '
          'void main() => run(A());',
      'chain':
          '$base abstract class Mid implements Base {} '
          'abstract class Low implements Mid {} '
          'class A implements Low $body $usesBase',
      'sealed_supertype':
          'sealed class Base {} sealed class Mid implements Base {} '
          'class A implements Mid {} class B implements Base {} '
          'int run(Base base) => switch (base) { A() => 1, B() => 2 }; '
          'void main() => print(run(A()) + run(B()));',
      'sdk_supertype':
          'abstract class Mid implements Exception {} '
          'class A implements Mid {} '
          'void main() { try { throw A(); } on Exception { print(1); } }',
      'enum_owner':
          '$base abstract class Mid implements Base {} '
          'enum A implements Mid { a; @override int go() => 1; } '
          'int run(Base base) => base.go(); void main() => print(run(A.a));',
      // `M` calls `go` without a qualifier, and nothing names `Base`.
      'mixin_owner':
          '$base abstract class Mid implements Base {} '
          'mixin M implements Mid { int more() => go(); } '
          'class A with M $body void main() => print(A().more());',
      'application_owner':
          'mixin Mid implements Exception {} mixin M { int more() => 1; } '
          'class A = Object with Mid, M; '
          'void main() { try { throw A(); } on Exception { print(A().more()); } }',
      // `N` needs `Base` from the superclass or from an earlier mixin.
      'later_on_clause':
          '$base mixin Mid implements Base {} '
          'mixin N on Base { int more() => 2; } '
          'class A with Mid, N implements Base $body '
          'void main() => print(A().more());',
      // Without the clause, an `A` isn't an `Object`.
      'extension_type':
          'abstract class Mid {} class B implements Mid {} '
          'extension type A(B b) implements Mid {} '
          'void main() { final Object a = A(B()); print(a); }',
      // Nothing names `Base`, but `go` is called through `A`.
      'member_of_supertype': memberOfSupertype,
      // `jsonEncode` calls `toJson` without a reference.
      'to_json_of_supertype':
          "import 'dart:convert'; "
          'abstract class Base { Map<String, Object?> toJson(); } '
          'abstract class Mid implements Base {} class A implements Mid { '
          '@override Map<String, Object?> toJson() => {}; } '
          'void main() => print(jsonEncode(A()));',
      // Without `Base`, `A.go` would override nothing.
      'overridden_member':
          '$base abstract class Mid implements Base {} class A implements Mid $body void main() => print(A().go());',
    };

    check(
      await removedTypes(sources),
    ).deepEquals({for (final name in sources.keys) name: <String>[]});
  });

  test(
    'keeps a type whose supertype has members that `kinds` leaves out',
    () async {
      check(
        await removedTypes({'a': memberOfSupertype}, kinds: const {.class$}),
      ).deepEquals({'a': <String>[]});
    },
  );

  test('keeps a type whose supertype only a type pattern names', () async {
    check(
      await removedTypes({
        'a':
            'abstract class Base {} abstract class Mid implements Base {} '
            'class A implements Mid {} void main() { '
            'final Object a = A(); switch (a) { case Base(): print(1); } }',
      }, unusedUnionMembers: true),
    ).deepEquals({'a': <String>[]});
  });

  test('keeps a type in every variant of a conditional import', () async {
    const variant = "import 'base.dart'; abstract class Mid implements Base {}";
    check(
      await removedTypes({
        'base': base,
        'io': variant,
        'web': variant,
        'main':
            "import 'base.dart'; "
            "import 'io.dart' if (dart.library.js_interop) 'web.dart'; "
            'class A implements Mid $body $usesBase',
      }),
    ).deepEquals({
      'base': <String>[],
      'io': <String>[],
      'web': <String>[],
      'main': <String>[],
    });
  });

  test('keeps a type but removes its unused members', () async {
    final root = writeTempPackage('clause_types', {
      'lib/a.dart':
          '$base abstract class Mid implements Base { void own(); } '
          'class A implements Mid { '
          '@override int go() => 1; @override void own() {} } $usesBase',
    }).path;

    final result = await Ciach(.new(rootPath: root)).run();

    check(result)
      ..unused.qualifiedNames.deepEquals(['Mid.own'])
      ..emptiedContainers
          .has('names', (it) => it.map((type) => type.name))
          .deepEquals(['Mid']);
  });

  const removable = {
    'supertype_named_too':
        '$base abstract class Mid implements Base {} class A implements Mid, Base $body $usesBase',
    'supertype_from_superclass':
        '$base class B implements Base $body mixin Mid implements Base {} '
        'mixin N on Base { int more() => go(); } class A extends B with Mid, N {} '
        'void main() => print(A().more());',
    'two_types_with_one_supertype':
        '$base abstract class First implements Base {} '
        'abstract class Second implements Base {} '
        'class A implements First, Second $body $usesBase',
    'implicit_enum_supertype':
        'abstract class Mid implements Enum {} enum A implements Mid { a } '
        'int run(Enum value) => value.index; void main() => print(run(A.a));',
    'mixin_without_supertype':
        'abstract class Mid {} mixin M implements Mid { int more() => 1; } '
        'class A with M {} void main() => print(A().more());',
    'mixin_application_without_supertype':
        'mixin Mid {} mixin M { int more() => 1; } class A = Object with Mid, M; void main() => print(A().more());',
    'no_supertype':
        'mixin Mid {} class A with Mid {} void main() => print(A());',
    'unused_chain':
        '$base abstract class Mid implements Base {} '
        'abstract class Low implements Mid {} '
        'class A implements Low $body void main() => print(A());',
  };

  for (final transitive in [true, false]) {
    test(
      'removes a type that no class needs, with transitive: $transitive',
      () async {
        check(await removedTypes(removable, transitive: transitive)).deepEquals(
          {
            'supertype_named_too': {'Mid'},
            'supertype_from_superclass': {'Mid'},
            'two_types_with_one_supertype': {'Second'},
            'implicit_enum_supertype': {'Mid'},
            'mixin_without_supertype': {'Mid'},
            'mixin_application_without_supertype': {'Mid'},
            'no_supertype': {'Mid'},
            'unused_chain': {'Base', 'Mid', 'Low'},
          },
        );
      },
    );
  }
}
