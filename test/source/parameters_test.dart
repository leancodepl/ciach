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

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/source/arguments.dart';
import 'package:ciach/src/source/parameters.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;
import 'package:test/scaffolding.dart';

import '../support/parsed_file.dart';

/// Reads parameters, their reads and the calls of a function as the analysis
/// server sees them: its tokens and outline.
void main() {
  late Directory tempDir;
  late LspClient client;
  var files = 0;

  setUpAll(() async {
    tempDir = .systemTemp.createTempSync('ciach_parameters_');
    client = await LspClient.start();
    await client.initialize(tempDir.uri);
    await client.waitForAnalysisComplete();
  });

  tearDownAll(() async {
    await client.dispose();
    tempDir.deleteSync(recursive: true);
  });

  /// Opens [source] as a new file, and returns it with its function, method
  /// or constructor named [name].
  Future<({String path, SourceIndex sources, Outline function})> index(
    String source,
    String name,
  ) async {
    final path = p.join(tempDir.path, 'lib${files++}.dart');
    // Not written to disk: when the whole suite ran, a later `references`
    // request then sometimes got no answer.
    client.didOpen(File(path).uri, source);
    final sources = SourceIndex()..cacheLines(path, source.split('\n'));
    await sources.semanticTokensOf(client, path);
    final function = (await client.outline(File(path).uri)).descendants
        .firstWhere(
          (node) =>
              node.element.name == name &&
              const <OutlineKind>{
                .function,
                .method,
                .constructor,
              }.contains(node.element.kind),
        );
    return (path: path, sources: sources, function: function);
  }

  group('parameterListOf', () {
    Future<List<String>> ownOf(String source, String name) async {
      final (:path, :sources, :function) = await index(source, name);
      return [
        for (final parameter
            in sources.parameterListOf(path, function)!.parameters)
          if (parameter.kind == .plain) parameter.name.text,
      ];
    }

    test(
      'lists positional, optional and named parameters of a function',
      () async {
        check(
          await ownOf('void f(int a, [int b = 0]) {}\n', 'f'),
        ).deepEquals(['a', 'b']);
        check(
          await ownOf('void f(int a, {int c = 1, required int d}) {}\n', 'f'),
        ).deepEquals(['a', 'c', 'd']);
      },
    );

    test('lists a `final` parameter outside a primary constructor', () async {
      const source = '''
void f(final int a, {final int b = 0}) {}
class C {
  C.named(final int a);
}
''';
      check(await ownOf(source, 'f')).deepEquals(['a', 'b']);
      check(await ownOf(source, 'C.named')).deepEquals(['a']);
    });

    test('lists the parameters of a generic function and method', () async {
      check(
        await ownOf('T f<T>(T a, [int b = 0]) => a;\n', 'f'),
      ).deepEquals(['a', 'b']);
      check(
        await ownOf('''
class C {
  void m<T>(T a, [int b = 0]) {}
}
''', 'm'),
      ).deepEquals(['a', 'b']);
    });

    test('lists the parameters of a method and a named constructor', () async {
      const source = '''
class C {
  C.named(int a, this.b);
  final int b;
  void m(int x) {}
}
''';
      check(await ownOf(source, 'C.named')).deepEquals(['a']);
      check(await ownOf(source, 'm')).deepEquals(['x']);
    });

    test(
      'leaves out the parameters of closures and function types inside',
      () async {
        check(
          await ownOf('''
void f(void Function(int inType) callback, int a) {
  [1].map((inClosure) => a);
}
''', 'f'),
        ).deepEquals(['callback', 'a']);
      },
    );

    test(
      'finds no `plain` parameter in `super.x` and the declaring parameters of a header',
      () async {
        const source = '''
class A(final int kept, int plain) {}
class B extends A {
  B(super.kept, super.plain, int own);
}
''';
        check(await ownOf(source, 'A')).deepEquals(['plain']);
        check(await ownOf(source, 'B')).deepEquals(['own']);
      },
    );

    test(
      'finds no `plain` parameter in each form of `super.x` in a primary constructor',
      () async {
        const source = '''
class A(int a, int Function(int) f, [int b = 0]) {}
class B(int super.a, int super.f(int inner), [super.b = 1, int own = 0]) extends A;
class C({required int c}) {}
class D({required super.c, int own = 0}) extends C;
''';
        check(await ownOf(source, 'B')).deepEquals(['own']);
        check(await ownOf(source, 'D')).deepEquals(['own']);
      },
    );

    test(
      'finds no `plain` parameter in each form of a declaring parameter and `this.x`',
      () async {
        const source = '''
class C(var int a, final b, covariant var int c, final int Function(int x) f, this.g, int plain, [final int d = 0]) {
  final int g;
}
class D(int plain, {required final int e});
''';
        check(await ownOf(source, 'C')).deepEquals(['plain']);
        check(await ownOf(source, 'D')).deepEquals(['plain']);
      },
    );

    test(
      'lists the parameters of a named and a `const` primary constructor',
      () async {
        check(
          await ownOf('class C.named(final int a, int plain);\n', 'C.named'),
        ).deepEquals(['plain']);
        check(
          await ownOf('class const C(final int a, int plain);\n', 'C'),
        ).deepEquals(['plain']);
      },
    );
  });

  group('isRead', () {
    Future<bool> isReadIn(String source) async {
      final (:path, :sources, :function) = await index(source, 'f');
      return sources.isRead(
        path,
        function.codeRange,
        sources.parameterListOf(path, function)!.parameters.first.name,
      );
    }

    test('is true for a read in the body', () async {
      check(await isReadIn('int f(int a) => a + 1;\n')).isTrue;
    });

    test('is false for a named argument of the same name', () async {
      check(
        await isReadIn('void f(int a) => g(a: 1);\nvoid g({int a = 0}) {}\n'),
      ).isFalse;
    });

    test('is true for a closure parameter of the same name', () async {
      check(
        await isReadIn('int f(int a) => [1].map((a) => a).length;\n'),
      ).isTrue;
    });

    test('is true for a file without semantic tokens', () async {
      final (:path, :sources, :function) = await index(
        'void f(int a) {}\n',
        'f',
      );
      final parameter = sources
          .parameterListOf(path, function)!
          .parameters
          .first
          .name;
      check(SourceIndex().isRead(path, function.codeRange, parameter)).isTrue;
    });
  });

  test('`canReadParameters` is true for a function that runs code', () async {
    const source = '''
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
''';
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
    final canRead = <String, bool>{};
    for (final name in expected.keys) {
      final (:path, :sources, :function) = await index(source, name);
      canRead[name] = sources.canReadParameters(path, function);
    }
    check(canRead).deepEquals(expected);
  });

  /// Returns [source]'s file and the references to [name] declared at
  /// [declaration], in source order.
  Future<({String path, SourceIndex sources, List<Location> refs})>
  referencesTo(String source, String name, Position declaration) async {
    final (:path, :sources, function: _) = await index(source, name);
    final uri = File(path).uri;
    final refs = await client.references(uri, declaration);
    return (
      path: path,
      sources: sources,
      refs: refs.sortedBy<num>(
        (ref) => sources.offsetOf(path, ref.range.start)!,
      ),
    );
  }

  group('argumentsOf', () {
    /// Returns, for each reference to [name] declared at [declaration] in
    /// [source], in source order, whether it is a call.
    Future<List<bool>> callsOf(
      String source,
      String name,
      Position declaration,
    ) async {
      final (path: _, :sources, :refs) = await referencesTo(
        source,
        name,
        declaration,
      );
      return [for (final ref in refs) sources.argumentsOf(ref) != null];
    }

    test('tells calls of a function from its tear-offs', () async {
      check(
        await callsOf(
          '''
void f(int a) {}
void use(List<int> xs) {
  f(1);
  f<Object?>;
  xs.forEach(f);
  (f)(1);
}
''',
          'f',
          const .new(line: 0, character: 5),
        ),
      ).deepEquals([true, false, false, false]);
    });

    test('tells calls of a method from its tear-offs', () async {
      check(
        await callsOf(
          '''
class C {
  void m(int a) {}
}
void use(C c, List<int> xs) {
  c.m(1);
  c..m(1);
  xs.forEach(c.m);
}
''',
          'm',
          const .new(line: 1, character: 7),
        ),
      ).deepEquals([true, true, false]);
    });

    test('tells calls of a constructor from its tear-offs', () async {
      check(
        await callsOf(
          '''
class C {
  C.named(int a);
}
void use() {
  C.named(1);
  final g = C.named;
}
''',
          'C.named',
          const .new(line: 1, character: 4),
        ),
      ).deepEquals([true, false]);
    });

    test('takes a generic call for a call', () async {
      check(
        await callsOf(
          '''
T f<T>(T a) => a;
void use() async {
  f<int>(1);
}
''',
          'f',
          const .new(line: 0, character: 2),
        ),
      ).deepEquals([true]);
    });

    /// Returns the text of the arguments of each reference to [name] declared
    /// at [declaration] in [source], in source order.
    Future<List<String?>> argumentTextsOf(
      String source,
      String name,
      Position declaration,
    ) async {
      final (:path, :sources, :refs) = await referencesTo(
        source,
        name,
        declaration,
      );
      return [
        for (final ref in refs)
          sources
              .argumentsOf(ref)
              ?.let((call) => sources.textOf(path, call.list.range)),
      ];
    }

    test(
      'finds the arguments of a call of a function, also a generic one',
      () async {
        check(
          await argumentTextsOf(
            '''
T f<T>(T a, [T? b]) => a;
void use() {
  f(1);
  f<int>(f(2, 3), 4);
}
''',
            'f',
            const .new(line: 0, character: 2),
          ),
        ).deepEquals(['(1)', '(f(2, 3), 4)', '(2, 3)']);
      },
    );

    test('finds the arguments of a call of a method and a cascade', () async {
      check(
        await argumentTextsOf(
          '''
class C {
  void m(int a) {}
}
void use(C c) {
  c.m(1);
  c..m(2);
}
''',
          'm',
          const .new(line: 1, character: 7),
        ),
      ).deepEquals(['(1)', '(2)']);
    });

    test('finds the arguments of `super(…)` and of an enum value', () async {
      check(
        await argumentTextsOf(
          '''
class A {
  A(int a);
}
class B extends A {
  B() : super(1);
}
''',
          'A',
          const .new(line: 1, character: 2),
        ),
      ).deepEquals(['(1)']);
      check(
        await argumentTextsOf(
          '''
enum E {
  a(1);
  const E(int w);
}
''',
          'E',
          const .new(line: 2, character: 8),
        ),
      ).deepEquals(['(1)']);
    });
  });

  test('`argumentsOf` tells the named arguments from the positional ones', () {
    final file = ParsedFile('final x = f(1, b: 2, 3, c: [b, 4]);');
    final arguments = file.sources.argumentsOf(file.reference('f', after: '='));
    check(arguments?.named).isNotNull().deepEquals({'b': 1, 'c': 3});
    check(arguments?.positional).isNotNull().deepEquals([0, 2]);
  });
}
