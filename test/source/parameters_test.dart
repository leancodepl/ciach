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

import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/source/parameters.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;
import 'package:test/test.dart';

/// Reads parameters, their reads and the calls of a function as the analysis
/// server sees them: its tokens, syntax nodes and outline.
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
  /// or constructor named [name] and the selection ranges at its parameter
  /// declarations.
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
    await ReferenceFetch(
      options: .new(rootPath: tempDir.path),
      sources: sources,
    ).fetchSelectionRanges(client, {
      path: {
        for (final token in sources.parameterDeclarations(path, function))
          token.start,
      },
    });
    return (path: path, sources: sources, function: function);
  }

  group('ownParameters', () {
    Future<List<String>> ownOf(String source, String name) async {
      final (:path, :sources, :function) = await index(source, name);
      return [
        for (final token in sources.ownParameters(path, function)) token.text,
      ];
    }

    test(
      'lists positional, optional and named parameters of a function',
      () async {
        expect(await ownOf('void f(int a, [int b = 0]) {}\n', 'f'), ['a', 'b']);
        expect(
          await ownOf('void f(int a, {int c = 1, required int d}) {}\n', 'f'),
          ['a', 'c', 'd'],
        );
      },
    );

    test('lists the parameters of a generic function and method', () async {
      expect(await ownOf('T f<T>(T a, [int b = 0]) => a;\n', 'f'), ['a', 'b']);
      expect(
        await ownOf('''
class C {
  void m<T>(T a, [int b = 0]) {}
}
''', 'm'),
        ['a', 'b'],
      );
    });

    test('lists the parameters of a method and a named constructor', () async {
      const source = '''
class C {
  C.named(int a, this.b);
  final int b;
  void m(int x) {}
}
''';
      expect(await ownOf(source, 'C.named'), ['a']);
      expect(await ownOf(source, 'm'), ['x']);
    });

    test('leaves out the parameters of closures and function types inside', () {
      return expectLater(
        ownOf('''
void f(void Function(int inType) callback, int a) {
  [1].map((inClosure) => a);
}
''', 'f'),
        completion(['callback', 'a']),
      );
    });

    test(
      'leaves out `super.x` and the declaring parameters of a header',
      () async {
        const source = '''
class A(final int kept, int plain) {}
class B extends A {
  B(super.kept, super.plain, int own);
}
''';
        expect(await ownOf(source, 'A'), ['plain']);
        expect(await ownOf(source, 'B'), ['own']);
      },
    );

    test(
      'leaves out each form of `super.x` in a primary constructor',
      () async {
        const source = '''
class A(int a, int Function(int) f, [int b = 0]) {}
class B(int super.a, int super.f(int inner), [super.b = 1, int own = 0]) extends A;
class C({required int c}) {}
class D({required super.c, int own = 0}) extends C;
''';
        expect(await ownOf(source, 'B'), ['own']);
        expect(await ownOf(source, 'D'), ['own']);
      },
    );

    test(
      'leaves out each form of a declaring parameter and `this.x`',
      () async {
        const source = '''
class C(var int a, final b, covariant var int c, final int Function(int x) f, this.g, int plain, [final int d = 0]) {
  final int g;
}
class D(int plain, {required final int e});
''';
        expect(await ownOf(source, 'C'), ['plain']);
        expect(await ownOf(source, 'D'), ['plain']);
      },
    );

    test(
      'lists the parameters of a named and a `const` primary constructor',
      () async {
        expect(
          await ownOf('class C.named(final int a, int plain);\n', 'C.named'),
          ['plain'],
        );
        expect(await ownOf('class const C(final int a, int plain);\n', 'C'), [
          'plain',
        ]);
      },
    );
  });

  group('isRead', () {
    Future<bool> isReadIn(String source) async {
      final (:path, :sources, :function) = await index(source, 'f');
      return sources.isRead(
        path,
        function.codeRange,
        sources.ownParameters(path, function).first,
      );
    }

    test('is true for a read in the body', () {
      return expectLater(
        isReadIn('int f(int a) => a + 1;\n'),
        completion(isTrue),
      );
    });

    test('is false for a named argument of the same name', () {
      return expectLater(
        isReadIn('void f(int a) => g(a: 1);\nvoid g({int a = 0}) {}\n'),
        completion(isFalse),
      );
    });

    test('is true for a closure parameter of the same name', () {
      return expectLater(
        isReadIn('int f(int a) => [1].map((a) => a).length;\n'),
        completion(isTrue),
      );
    });

    test('is true for a file without semantic tokens', () async {
      final (:path, :sources, :function) = await index(
        'void f(int a) {}\n',
        'f',
      );
      final parameter = sources.ownParameters(path, function).first;
      expect(SourceIndex().isRead(path, function.codeRange, parameter), isTrue);
    });
  });

  group('hasBody', () {
    Future<bool> hasBodyIn(String source, String name) async {
      final (:path, :sources, :function) = await index(source, name);
      final first = sources.ownParameters(path, function).first;
      return sources.hasBody(
        path,
        function,
        sources.parameterListOf(path, function, first)!,
      );
    }

    test('is true for the arrow body of a generic function', () {
      return expectLater(
        hasBodyIn('T f<T>(T a) => a;\n', 'f'),
        completion(isTrue),
      );
    });

    test('is true for a block, an empty block and an arrow body', () async {
      expect(await hasBodyIn('void f(int a) { print(1); }\n', 'f'), isTrue);
      expect(await hasBodyIn('void f(int a) {}\n', 'f'), isTrue);
      expect(await hasBodyIn('int f(int a) => 1;\n', 'f'), isTrue);
    });

    test('is false for an abstract method and an external function', () async {
      expect(
        await hasBodyIn('''
abstract class C {
  void m(int a);
}
''', 'm'),
        isFalse,
      );
      expect(await hasBodyIn('external void f(int a);\n', 'f'), isFalse);
    });
  });

  group('isExternal', () {
    const source = '''
class C {
  external factory C(int a);
  external C.named(int a);
  C.plain(int a);
}
''';

    Future<bool> isExternalIn(String name) async {
      final (:path, :sources, :function) = await index(source, name);
      final first = sources.ownParameters(path, function).first;
      return sources.isExternal(
        path,
        function,
        sources.parameterListOf(path, function, first)!,
      );
    }

    test(
      'is true for an `external` factory and generative constructor',
      () async {
        expect(await isExternalIn('C'), isTrue);
        expect(await isExternalIn('C.named'), isTrue);
      },
    );

    test('is false for a constructor with no body', () {
      return expectLater(isExternalIn('C.plain'), completion(isFalse));
    });

    test('is false for a file without semantic tokens', () async {
      final (:path, :sources, :function) = await index(source, 'C.named');
      final first = sources.ownParameters(path, function).first;
      expect(
        SourceIndex().isExternal(
          path,
          function,
          sources.parameterListOf(path, function, first)!,
        ),
        isFalse,
      );
    });
  });

  /// Returns [source]'s file and the references to [name] declared at
  /// [declaration], in source order, with the selection ranges at their
  /// starts cached.
  Future<({String path, SourceIndex sources, List<Location> refs})>
  referencesTo(String source, String name, Position declaration) async {
    final (:path, :sources, function: _) = await index(source, name);
    final uri = File(path).uri;
    final refs = await client.references(uri, declaration);
    final ranges = await client.selectionRanges(uri, [
      for (final ref in refs) ref.range.start,
    ]);
    for (final (i, ref) in refs.indexed) {
      sources.cacheSelectionRange(path, ref.range.start, ranges[i]!);
    }
    return (
      path: path,
      sources: sources,
      refs: refs.sortedBy<num>(
        (ref) => sources.offsetOf(path, ref.range.start)!,
      ),
    );
  }

  group('isCall', () {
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
      return [for (final ref in refs) sources.isCall(ref)];
    }

    test('tells calls of a function from its tear-offs', () {
      return expectLater(
        callsOf(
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
        completion([true, false, false, false]),
      );
    });

    test('tells calls of a method from its tear-offs', () {
      return expectLater(
        callsOf(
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
        completion([true, true, false]),
      );
    });

    test('tells calls of a constructor from its tear-offs', () {
      return expectLater(
        callsOf(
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
        completion([true, false]),
      );
    });

    test('takes a generic call for a call', () {
      return expectLater(
        callsOf(
          '''
T f<T>(T a) => a;
void use() {
  f<int>(1);
}
''',
          'f',
          const .new(line: 0, character: 2),
        ),
        completion([true]),
      );
    });
  });

  group('argumentListOf', () {
    /// Returns the text of the arguments of each reference to [name] declared
    /// at [declaration] in [source], in source order.
    Future<List<String?>> argumentsOf(
      String source,
      String name,
      Position declaration,
    ) async {
      final (:path, :sources, :refs) = await referencesTo(
        source,
        name,
        declaration,
      );
      await ReferenceFetch(
        options: .new(rootPath: tempDir.path),
        sources: sources,
      ).fetchSelectionRanges(client, {
        path: {for (final ref in refs) ?sources.closingParenthesisOf(ref)},
      });
      return [
        for (final ref in refs)
          sources
              .argumentListOf(ref)
              ?.let(
                (list) => source.substring(
                  sources.offsetOf(path, list.start)!,
                  sources.offsetOf(path, list.end),
                ),
              ),
      ];
    }

    test('finds the arguments of a call of a function, also a generic one', () {
      return expectLater(
        argumentsOf(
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
        completion(['(1)', '(f(2, 3), 4)', '(2, 3)']),
      );
    });

    test('finds the arguments of a call of a method and a cascade', () {
      return expectLater(
        argumentsOf(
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
        completion(['(1)', '(2)']),
      );
    });

    test('finds the arguments of `super(…)` and of an enum value', () async {
      expect(
        await argumentsOf(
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
        ['(1)'],
      );
      expect(
        await argumentsOf(
          '''
enum E {
  a(1);
  const E(int w);
}
''',
          'E',
          const .new(line: 2, character: 8),
        ),
        ['(1)'],
      );
    });
  });
}
