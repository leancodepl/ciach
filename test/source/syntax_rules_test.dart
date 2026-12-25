import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/conventions/flutter_widgets.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart'
    show DocumentSymbol, Location, Position, Range, SymbolKind;
import 'package:test/scaffolding.dart';

void main() {
  late Directory tempDir;
  late String path;
  late SourceIndex sources;

  setUp(() {
    tempDir = .systemTemp.createTempSync('ciach_syntax_test_');
    path = p.join(tempDir.path, 'a.dart');
    sources = .new();
  });

  tearDown(() {
    tempDir.deleteSync(recursive: true);
  });

  Position at(int line, int character) =>
      .new(line: line, character: character);

  Range range(int l1, int c1, int l2, int c2) =>
      .new(start: at(l1, c1), end: at(l2, c2));

  SemanticToken token(
    int line,
    int character,
    String text,
    String type, {
    Set<String> modifiers = const {},
  }) => .new(
    line: line,
    character: character,
    length: text.length,
    type: type,
    modifiers: modifiers,
    text: text,
  );

  /// Loads [source] into [sources] with the given tokens.
  void load(String source, List<SemanticToken> tokens) {
    File(path).writeAsStringSync(source);
    sources
      ..cacheLines(path, source.split('\n'))
      ..cacheSemanticTokens(path, tokens);
  }

  Location ref(int line, int character, int length) => .new(
    uri: File(path).uri.toString(),
    range: .new(start: at(line, character), end: at(line, character + length)),
  );

  test('`isPatternRef` is true for a type that heads a whole pattern', () {
    const expected = {
      'if (s case ^Circle()) {}': true,
      'if (s case ^Circle(r: 1) when a) {}': true,
      'if (s case ^Circle c) {}': true,
      'switch (s) { case ^Circle(): break; }': true,
      'final a = switch (s) { ^Circle() => 1, };': true,
      'if (s case final ^Circle c) {}': false,
      'if (s case ^Circle() || Square()) {}': false,
      'if (s case Box(of: ^Circle())) {}': false,
      'if (s case (^Circle())) {}': false,
      'if (s case List<^Circle>()) {}': false,
      'if (s case ^Circle.unit) {}': false,
      'final c = ^Circle();': false,
      'if (s is ^Circle) {}': false,
      // The syntax is unknown after an error.
      'if (s case ^Circle()) {': false,
    };
    check({
      for (final code in expected.keys)
        code: () {
          final [before, after] = 'void f() { $code }'.split('^');
          load('$before$after', const []);
          return sources.isPatternRef(ref(0, before.length, 6));
        }(),
    }).deepEquals(expected);
  });

  group('.values', () {
    const source = '''
enum Color {
  red;
  static bool any2(bool Function(Color) f) => values.any(f);
  bool has(Object x) => Color.values.contains(x) || x.values;
}
''';
    final tokens = [
      token(0, 5, 'Color', 'enum', modifiers: {'declaration'}),
      token(2, 46, 'values', 'property', modifiers: {'static'}),
      token(3, 24, 'Color', 'enum'),
      token(3, 30, 'values', 'property', modifiers: {'static'}),
      token(3, 54, 'values', 'source'),
    ];
    Candidate enumCandidate() {
      final symbol = DocumentSymbol(
        name: 'Color',
        kind: .enum$,
        range: range(0, 0, 4, 1),
        selectionRange: range(0, 5, 0, 10),
      );
      return .new(
        uri: File(path).uri,
        path: path,
        symbol: symbol,
        outline: .new(
          element: const .new(kind: .enum$, name: 'Color'),
          range: range(0, 0, 4, 1),
          codeRange: range(0, 0, 4, 1),
          children: const [],
        ),
        container: null,
        isEnumValue: false,
        isPreventInstantiationCtor: false,
      );
    }

    setUp(() => load(source, tokens));

    test('a reference followed by .values is a values reference', () {
      check(sources.isDotValuesRef(ref(3, 24, 5))).isTrue;
    });

    test('a bare values in the body counts as own iteration', () {
      check(sources.enumIteratesOwnValues(enumCandidate())).isTrue;
    });

    test('a values with a receiver is not bare', () {
      sources.cacheSemanticTokens(path, [tokens[0], tokens[3]]);
      check(sources.enumIteratesOwnValues(enumCandidate())).isFalse;
    });

    test('a bare values after a spread counts as own iteration', () {
      load(
        '''
enum Color {
  red;
  static List<Color> get all => [...values];
}
''',
        [token(2, 36, 'values', 'property')],
      );
      check(sources.enumIteratesOwnValues(enumCandidate())).isTrue;
    });

    test('both are assumed in a file with a syntax error', () {
      load('enum Color { red; int f() => Color..values ; } }', [
        token(0, 36, 'values', 'property'),
      ]);
      check(sources.enumIteratesOwnValues(enumCandidate())).isTrue;
      check(sources.isDotValuesRef(ref(0, 29, 5))).isTrue;
    });
  });

  group('isRedirectingFactory', () {
    // A declaration's node spans its doc comment, as the outline's range does.
    const source = '''
class Foo {
  /// Doc.
  factory Foo.a() = Bar.named;
  factory Foo.b() => Bar();
  Foo.c() : this.a();
}
''';
    final tokens = [
      token(1, 2, '/// Doc.', 'comment', modifiers: {'documentation'}),
      token(2, 2, 'factory', 'keyword'),
      token(2, 10, 'Foo', 'class', modifiers: {'constructor', 'declaration'}),
      token(2, 14, 'a', 'method', modifiers: {'constructor', 'declaration'}),
      token(2, 20, 'Bar', 'class'),
      token(2, 24, 'named', 'method', modifiers: {'constructor'}),
      token(3, 2, 'factory', 'keyword'),
      token(3, 10, 'Foo', 'class', modifiers: {'constructor', 'declaration'}),
      token(3, 14, 'b', 'method', modifiers: {'constructor', 'declaration'}),
      token(3, 21, 'Bar', 'class', modifiers: {'constructor'}),
      token(4, 2, 'Foo', 'class', modifiers: {'constructor', 'declaration'}),
      token(4, 6, 'c', 'method', modifiers: {'constructor', 'declaration'}),
      token(4, 17, 'a', 'method', modifiers: {'constructor'}),
    ];
    Candidate ctor(
      String name,
      Range codeRange,
      Range nameRange, {
      Range? fullRange,
    }) => .new(
      uri: File(path).uri,
      path: path,
      symbol: .new(
        name: name,
        kind: .constructor,
        range: codeRange,
        selectionRange: nameRange,
      ),
      outline: .new(
        element: .new(kind: .constructor, name: name),
        range: fullRange ?? codeRange,
        codeRange: codeRange,
        children: const [],
      ),
      container: 'Foo',
      isEnumValue: false,
      isPreventInstantiationCtor: false,
    );

    setUp(() => load(source, tokens));

    test("a target that is the declaration's own child redirects", () {
      final a = ctor(
        'Foo.a',
        range(2, 2, 2, 30),
        range(2, 14, 2, 15),
        fullRange: range(1, 2, 2, 30),
      );
      check(sources.isRedirectingFactory(a)).isTrue;
    });

    test('`isFactory` reads the keyword, and is true without tokens', () {
      final a = ctor('Foo.a', range(2, 2, 2, 30), range(2, 14, 2, 15)).outline;
      final c = ctor('Foo.c', range(4, 2, 4, 21), range(4, 6, 4, 7)).outline;
      check(sources.isFactory(path, a)).isTrue;
      check(sources.isFactory(path, c)).isFalse;
      load(source, const []);
      check(sources.isFactory(path, c)).isTrue;
    });

    test('an expression body does not, nor does a generative constructor', () {
      final b = ctor('Foo.b', range(3, 2, 3, 27), range(3, 14, 3, 15));
      check(sources.isRedirectingFactory(b)).isFalse;
      final c = ctor('Foo.c', range(4, 2, 4, 21), range(4, 6, 4, 7));
      check(sources.isRedirectingFactory(c)).isFalse;
    });
  });

  test('`fieldsWithoutValue` treats a field as `final` without tokens', () {
    Outline outline(OutlineKind kind, Range range, Range name) => .new(
      element: .new(kind: kind, name: 'x', range: name),
      range: range,
      codeRange: name,
      children: const [],
    );
    final type = Outline(
      element: const .new(kind: .class$, name: 'C'),
      range: range(0, 0, 0, 19),
      codeRange: range(0, 0, 0, 19),
      children: [outline(.field, range(0, 10, 0, 17), range(0, 15, 0, 16))],
    );
    const source = 'class C { int? x; }';
    load(source, [token(0, 10, 'int', 'class')]);
    check(sources.fieldsWithoutValue(path, type).single.isFinal).isFalse;
    load(source, const []);
    check(sources.fieldsWithoutValue(path, type).single.isFinal).isTrue;
  });

  group('isStatic', () {
    const source = '''
class C {
  static void s() {}
  void i() {}
}
''';
    final tokens = [
      token(1, 2, 'static', 'keyword'),
      token(1, 9, 'void', 'keyword', modifiers: {'void'}),
      token(1, 14, 's', 'method', modifiers: {'declaration', 'static'}),
      token(2, 2, 'void', 'keyword', modifiers: {'void'}),
      token(2, 7, 'i', 'method', modifiers: {'declaration', 'instance'}),
    ];

    DocumentSymbol method(String name, Position start) => .new(
      name: name,
      kind: .method,
      range: .new(start: start, end: at(start.line, 20)),
      selectionRange: .new(
        start: start,
        end: at(start.line, start.character + 1),
      ),
    );

    setUp(() => load(source, tokens));

    test('is true for a static method and false for an instance method', () {
      check(sources.isStatic(path, method('s', at(1, 14)))).isTrue;
      check(sources.isStatic(path, method('i', at(2, 7)))).isFalse;
    });

    test('is false for a file without semantic tokens', () {
      final other = p.join(tempDir.path, 'b.dart');
      check(sources.isStatic(other, method('s', at(1, 14)))).isFalse;
    });
  });

  group('isDeclaredInTypeHeader', () {
    const source = '''
class Point(var int x) {
  int get sum => x;
}
''';
    final classRange = range(0, 0, 2, 1);
    final classOutline = Outline(
      element: const .new(kind: .class$, name: 'Point'),
      range: classRange,
      codeRange: classRange,
      children: const [],
    );
    Candidate member(String name, SymbolKind kind, Range nameRange) => .new(
      uri: File(path).uri,
      path: path,
      symbol: .new(
        name: name,
        kind: kind,
        range: nameRange,
        selectionRange: nameRange,
      ),
      outline: .new(
        element: .new(kind: .field, name: name),
        range: nameRange,
        codeRange: nameRange,
        children: const [],
      ),
      container: 'Point',
      containerOutline: classOutline,
      isEnumValue: false,
      isPreventInstantiationCtor: false,
    );

    setUp(() => load(source, const []));

    test('a declaring parameter is in the header', () {
      check(
        sources.isDeclaredInTypeHeader(
          member('x', .field, range(0, 20, 0, 21)),
        ),
      ).isTrue;
    });

    test('a body member is not', () {
      check(
        sources.isDeclaredInTypeHeader(
          member('sum', .property, range(1, 10, 1, 13)),
        ),
      ).isFalse;
    });

    test('a declaring parameter of a syntax that is unknown is', () {
      load('class Point(var int x) { int ; }', const []);
      check(sources.isNameInTypeHeader(path, at(0, 20))).isTrue;
    });
  });

  test('`isMixinApplicationSuperclass` finds the `A` of `class B = A`', () {
    const expected = {
      'class B = ^A /* c */ with M;': true,
      'class B = ^A<int> with M;': true,
      'class B = C with ^A;': false,
      'class B = C<^A> with M;': false,
      'class B extends ^A with M {}': false,
      // The syntax is unknown after an error.
      'class B extends ^A with M {': true,
    };
    check({
      for (final code in expected.keys)
        code: () {
          final [before, after] = code.split('^');
          load('$before$after', const []);
          return sources.isMixinApplicationSuperclass(ref(0, before.length, 1));
        }(),
    }).deepEquals(expected);
  });

  test('`isStatePairingReference` finds the widget of an `extends State`', () {
    const expected = {
      'class _S extends State<^Foo> {}': true,
      'class _S extends w.State<^Foo> with M {}': true,
      'class _S extends State<Bar<^Foo>> {}': false,
      'class _S extends State<^Foo, Bar> {}': false,
      'class _S extends Other<^Foo> {}': false,
      'class _S implements State<^Foo> {}': false,
      'final State<^Foo> s = State();': false,
    };
    check({
      for (final code in expected.keys)
        code: () {
          final [before, after] = code.split('^');
          load('$before$after', const []);
          return sources.isStatePairingReference(ref(0, before.length, 3));
        }(),
    }).deepEquals(expected);
  });
}
