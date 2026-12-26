/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/source/arguments.dart';
import 'package:ciach/src/source/parameters.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:test/scaffolding.dart';

import '../support/analysis_server.dart';
import '../support/parsed_file.dart';

/// Reads parameters, their reads and the calls of a function as the analysis
/// server sees them: its tokens and outline.
void main() {
  late AnalysisServer server;

  setUpAll(() async => server = await .start());

  /// Returns the function, method or constructor of [file] named [name].
  Future<Outline> functionIn(ParsedFile file, String name) async =>
      (await server.client.outline(file.uri)).descendants.firstWhere(
        (node) =>
            node.element.name == name &&
            const <OutlineKind>{
              .function,
              .method,
              .constructor,
            }.contains(node.element.kind),
      );

  test('`parameterListOf` finds the `plain` parameters', () async {
    const superInBody = '''
class A(final int kept, int plain) {}
class B extends A {
  B(super.kept, super.plain, int own);
}
''';
    const superInHeader = '''
class A(int a, int Function(int) f, [int b = 0]) {}
class B(int super.a, int super.f(int inner), [super.b = 1, int own = 0]) extends A;
class C({required int c}) {}
class D({required super.c, int own = 0}) extends C;
''';
    const declaring = '''
class C(var int a, final b, covariant var int c, final int Function(int x) f, this.g, int plain, [final int d = 0]) {
  final int g;
}
class D(int plain, {required final int e});
''';
    const expected = {
      ('void f(int a, [int b = 0]) {}', 'f'): ['a', 'b'],
      ('void f(int a, {int c = 1, required int d}) {}', 'f'): ['a', 'c', 'd'],
      ('T f<T>(T a, [int b = 0]) => a;', 'f'): ['a', 'b'],
      ('class C { void m(int x) {} }', 'm'): ['x'],
      ('class C { void m<T>(T a, [int b = 0]) {} }', 'm'): ['a', 'b'],
      ('class C { C.named(int a, this.b); final int b; }', 'C.named'): ['a'],
      // `final` declares a field only in a primary constructor.
      ('void f(final int a, {final int b = 0}) {}', 'f'): ['a', 'b'],
      ('class C { C.named(final int a); }', 'C.named'): ['a'],
      ('class C.named(final int a, int plain);', 'C.named'): ['plain'],
      ('class const C(final int a, int plain);', 'C'): ['plain'],
      (declaring, 'C'): ['plain'],
      (declaring, 'D'): ['plain'],
      (superInBody, 'A'): ['plain'],
      (superInBody, 'B'): ['own'],
      (superInHeader, 'B'): ['own'],
      (superInHeader, 'D'): ['own'],
      // Parameters that are functions, without `Function` in their types.
      (
        'void f(int a, int cb(int x), int cn(int y)?, T g<T>(T z), {void h()}) {}',
        'f',
      ): [
        'a',
        'cb',
        'cn',
        'g',
        'h',
      ],
      ('void f({required int cb(int x), void h() = g}) {}', 'f'): ['cb', 'h'],
      (
        'class C { C(this.a(int x), int b(int y)); final int Function(int) a; }',
        'C',
      ): [
        'b',
      ],
      ('class C(final int a(int x), int b(int y));', 'C'): ['b'],
      // The parameters of a function type and of a closure.
      (
        'void f(void Function(int inType) g, int a) { [1].map((b) => a); }',
        'f',
      ): [
        'g',
        'a',
      ],
    };

    Future<List<String>> plainIn(String source, String name) async {
      final file = await server.open(source);
      final function = await functionIn(file, name);
      return [
        for (final parameter
            in file.sources.parameterListOf(file.path, function)!.parameters)
          if (parameter.kind == .plain) parameter.name.text,
      ];
    }

    check({
      for (final (source, name) in expected.keys)
        (source, name): await plainIn(source, name),
    }).deepEquals(expected);
  });

  group('`isRead`', () {
    /// Returns whether the function `f` of [source] reads its first parameter,
    /// by the semantic tokens in [sources] or else those of the server.
    Future<bool> isReadIn(String source, {SourceIndex? sources}) async {
      final file = await server.open(source);
      final function = await functionIn(file, 'f');
      return (sources ?? file.sources).isRead(
        file.path,
        function.codeRange,
        file.sources
            .parameterListOf(file.path, function)!
            .parameters
            .first
            .name,
      );
    }

    test(
      'is true for a read or a closure parameter of the same name',
      () async {
        const expected = {
          'int f(int a) => a + 1;': true,
          'int f(int a) => [1].map((a) => a).length;': true,
          'void f(int a) => g(a: 1); void g({int a = 0}) {}': false,
        };
        check({
          for (final source in expected.keys) source: await isReadIn(source),
        }).deepEquals(expected);
      },
    );

    test('is true for a file without semantic tokens', () async {
      check(await isReadIn('void f(int a) {}', sources: .new())).isTrue;
    });
  });

  test('`canReadParameters` is true for a function that runs code', () async {
    final file = await server.open('''
int arrow(int a) => 1;
T generic<T>(T a) => a;
void block(int a) {}
external void outside(int a);
abstract class C {
  factory C(int a) = D;
  external factory C.outside(int a);
  external C.outsideToo(int a);
  C.plain(int a);
  void method(int a);
}
class D(int a) implements C;
''');
    const expected = {
      'arrow': true,
      'generic': true,
      'block': true,
      'outside': false,
      'C': false,
      'C.outside': false,
      'C.outsideToo': false,
      'C.plain': true,
      'method': false,
      'D': true,
    };
    check({
      for (final name in expected.keys)
        name: file.sources.canReadParameters(
          file.path,
          await functionIn(file, name),
        ),
    }).deepEquals(expected);
  });

  test(
    '`argumentsOf` finds the arguments of a call, and none of a tear-off',
    () async {
      // For each source and the start of a declaration in it, the arguments at
      // each reference to the declaration.
      const expected = {
        (
          'void f(int a) { f(1); f<Object?>; [1].forEach(f); (f)(1); }',
          'f(int a',
        ): [
          '(1)',
          null,
          null,
          null,
        ],
        (
          'T f<T>(T a, [T? b]) => a; void use() { f(1); f<int>(f(2, 3), 4); }',
          'f<T>',
        ): [
          '(1)',
          '(f(2, 3), 4)',
          '(2, 3)',
        ],
        (
          'class C { void m(int a) {} } void use(C c) { c.m(1); c..m(2); [1].forEach(c.m); }',
          'm(int a',
        ): [
          '(1)',
          '(2)',
          null,
        ],
        (
          'class C { C.named(int a); } void use() { C.named(1); final g = C.named; }',
          'named(int a',
        ): [
          '(1)',
          null,
        ],
        (
          'class A { A(int a); } class B extends A { B() : super(1); }',
          'A(int a',
        ): [
          '(1)',
        ],
        ('enum E { a(1); const E(int w); }', 'E(int w'): ['(1)'],
      };

      Future<List<String?>> argumentsIn(
        String source,
        String declaration,
      ) async {
        final file = await server.open(source);
        return [
          for (final ref in await server.references(
            file,
            file.positionOf(declaration),
          ))
            file.sources
                .argumentsOf(ref)
                ?.let(
                  (call) => file.sources.textOf(file.path, call.list.range),
                ),
        ];
      }

      check({
        for (final (source, declaration) in expected.keys)
          (source, declaration): await argumentsIn(source, declaration),
      }).deepEquals(expected);
    },
  );

  test('`argumentsOf` tells the named arguments from the positional ones', () {
    final file = ParsedFile('final x = f(1, b: 2, 3, c: [b, 4]);');
    check(file.sources.argumentsOf(file.reference('f'))).isNotNull()
      ..has(
        'named',
        (a) => a.named.map((name, value) => .new(name, value.first.lexeme)),
      ).deepEquals({'b': 'b', 'c': 'c'})
      ..has(
        'positional',
        (a) => a.positional.map((value) => value.first.lexeme),
      ).deepEquals(['1', '3']);
  });
}
