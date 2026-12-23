import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/conventions/flutter_widgets.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart'
    show DocumentSymbol, Location, Position, Range, SelectionRange, SymbolKind;
import 'package:test/test.dart';

/// The structural rules, against node chains shaped like the server's.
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

  /// A chain of nodes, innermost first.
  SelectionRange chain(List<Range> ranges) {
    SelectionRange? node;
    for (final r in ranges.reversed) {
      node = .new(range: r, parent: node);
    }
    return node!;
  }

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

  /// Loads [source] into [sources] with the given tokens and node chains.
  void load(
    String source,
    List<SemanticToken> tokens,
    Map<Position, SelectionRange> nodes,
  ) {
    File(path).writeAsStringSync(source);
    sources
      ..cacheLines(path, source.split('\n'))
      ..cacheSemanticTokens(path, tokens);
    for (final MapEntry(key: position, value: node) in nodes.entries) {
      sources.cacheSelectionRange(path, position, node);
    }
  }

  Location ref(int line, int character, int length) => .new(
    uri: File(path).uri.toString(),
    range: .new(start: at(line, character), end: at(line, character + length)),
  );

  group('isPatternRef', () {
    const source = '''
String describe(Shape s) => switch (s) {
  Circle() => 'circle',
};
void f(Shape s) {
  if (s case Circle()) {}
  final c = Circle();
  if (s case final Circle c) {}
}
''';
    final tokens = [
      token(0, 28, 'switch', 'keyword', modifiers: {'control'}),
      token(1, 2, 'Circle', 'class'),
      token(4, 2, 'if', 'keyword', modifiers: {'control'}),
      token(4, 8, 'case', 'keyword', modifiers: {'control'}),
      token(4, 13, 'Circle', 'class'),
      token(5, 2, 'final', 'keyword'),
      token(5, 12, 'Circle', 'class', modifiers: {'constructor'}),
      token(6, 2, 'if', 'keyword', modifiers: {'control'}),
      token(6, 8, 'case', 'keyword', modifiers: {'control'}),
      token(6, 13, 'final', 'keyword'),
      token(6, 19, 'Circle', 'class'),
    ];
    final nodes = {
      // Circle > Circle() > Circle() => 'circle' > switch (s) {…}
      at(1, 2): chain([
        range(1, 2, 1, 8),
        range(1, 2, 1, 10),
        range(1, 2, 1, 22),
        range(0, 28, 2, 1),
      ]),
      // Circle > Circle() > case Circle() > if (…) {}
      at(4, 13): chain([
        range(4, 13, 4, 19),
        range(4, 13, 4, 21),
        range(4, 8, 4, 21),
        range(4, 2, 4, 25),
      ]),
      // Circle > Circle() > final c = Circle() > { … }
      at(5, 12): chain([
        range(5, 12, 5, 18),
        range(5, 12, 5, 20),
        range(5, 2, 5, 20),
        range(3, 16, 7, 1),
      ]),
      // Circle > final Circle c > case final Circle c > if (…) {}
      at(6, 19): chain([
        range(6, 19, 6, 25),
        range(6, 13, 6, 27),
        range(6, 8, 6, 27),
        range(6, 2, 6, 31),
      ]),
    };

    setUp(() => load(source, tokens, nodes));

    test('a switch-expression arm and an if-case are patterns', () {
      expect(sources.isPatternRef(ref(1, 2, 6)), isTrue);
      expect(sources.isPatternRef(ref(4, 13, 6)), isTrue);
    });

    test('a construction is not, nor is a position without nodes', () {
      expect(sources.isPatternRef(ref(5, 12, 6)), isFalse);
      expect(sources.isPatternRef(ref(0, 16, 5)), isFalse);
    });

    test('the type of a variable pattern is not', () {
      expect(sources.isPatternRef(ref(6, 19, 6)), isFalse);
    });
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
    final nodes = {
      // bare: values > values.any(f)
      at(2, 46): chain([range(2, 46, 2, 52), range(2, 46, 2, 59)]),
      // qualified, at the enum name: Color > Color.values > Color.values.contains(x)
      at(3, 24): chain([
        range(3, 24, 3, 29),
        range(3, 24, 3, 36),
        range(3, 24, 3, 48),
      ]),
      // qualified, at `values`: values > Color.values
      at(3, 30): chain([range(3, 30, 3, 36), range(3, 24, 3, 36)]),
    };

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

    setUp(() => load(source, tokens, nodes));

    test('a reference followed by .values is a values reference', () {
      expect(sources.isDotValuesRef(ref(3, 24, 5)), isTrue);
    });

    test('a bare values in the body counts as own iteration', () {
      expect(sources.enumIteratesOwnValues(enumCandidate()), isTrue);
      expect(sources.valuesTokensIn(enumCandidate()).map((t) => t.line), [
        2,
        3,
      ]);
    });

    test('a values with a receiver is not bare', () {
      // Only the `Color.values` token has nodes: its parent starts at `Color`.
      sources.cacheSemanticTokens(path, [tokens[0], tokens[3]]);
      expect(sources.enumIteratesOwnValues(enumCandidate()), isFalse);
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
    final nodes = {
      // named > Bar.named > /// Doc. … = Bar.named; > { … }
      at(2, 24): chain([
        range(2, 24, 2, 29),
        range(2, 20, 2, 29),
        range(1, 2, 2, 30),
        range(0, 10, 5, 1),
      ]),
      // Bar > Bar() > => Bar(); > factory Foo.b() => Bar();
      at(3, 21): chain([
        range(3, 21, 3, 24),
        range(3, 21, 3, 26),
        range(3, 18, 3, 27),
        range(3, 2, 3, 27),
      ]),
    };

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

    setUp(() => load(source, tokens, nodes));

    test("a target that is the declaration's own child redirects", () {
      final a = ctor(
        'Foo.a',
        range(2, 2, 2, 30),
        range(2, 14, 2, 15),
        fullRange: range(1, 2, 2, 30),
      );
      expect(sources.redirectProbePosition(a), at(2, 24));
      expect(sources.isRedirectingFactory(a), isTrue);
    });

    test('an expression body does not, nor does a generative constructor', () {
      final b = ctor('Foo.b', range(3, 2, 3, 27), range(3, 14, 3, 15));
      expect(sources.isRedirectingFactory(b), isFalse);
      final c = ctor('Foo.c', range(4, 2, 4, 21), range(4, 6, 4, 7));
      expect(sources.redirectProbePosition(c), isNull);
      expect(sources.isRedirectingFactory(c), isFalse);
    });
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

    setUp(() => load(source, tokens, const {}));

    test('is true for a static method and false for an instance method', () {
      expect(sources.isStatic(path, method('s', at(1, 14))), isTrue);
      expect(sources.isStatic(path, method('i', at(2, 7))), isFalse);
    });

    test('is false for a file without semantic tokens', () {
      final other = p.join(tempDir.path, 'b.dart');
      expect(sources.isStatic(other, method('s', at(1, 14))), isFalse);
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
    final nodes = {
      // var int x > (var int x) > Point(var int x) > class Point(var int x) { … }
      at(0, 20): chain([
        range(0, 12, 0, 21),
        range(0, 11, 0, 22),
        range(0, 6, 0, 22),
        classRange,
      ]),
      // int get sum => x; > { … } > class …
      at(1, 10): chain([range(1, 2, 1, 19), range(0, 23, 2, 1), classRange]),
    };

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

    setUp(() => load(source, const [], nodes));

    test('a declaring parameter is in the header', () {
      expect(
        sources.isDeclaredInTypeHeader(
          member('x', .field, range(0, 20, 0, 21)),
        ),
        isTrue,
      );
    });

    test('a name is not in the header of a missing type', () {
      expect(sources.isNameInTypeHeader(path, at(0, 20), null), isFalse);
    });

    test('a body member is not, nor is one without nodes', () {
      expect(
        sources.isDeclaredInTypeHeader(
          member('sum', .property, range(1, 10, 1, 13)),
        ),
        isFalse,
      );
      expect(
        sources.isDeclaredInTypeHeader(
          member('other', .property, range(1, 14, 1, 15)),
        ),
        isFalse,
      );
    });
  });

  group('isMixinApplicationSuperclass', () {
    const source = 'class B = A /* c */ with M;';
    final tokens = [
      token(0, 10, 'A', 'class'),
      token(0, 12, '/* c */', 'comment'),
      token(0, 20, 'with', 'keyword'),
      token(0, 25, 'M', 'mixin'),
    ];
    // A > class B = A /* c */ with M;
    final nodes = {
      at(0, 10): chain([range(0, 10, 0, 11), range(0, 0, 0, 27)]),
    };

    test('is true when a comment stands before `with`', () {
      load(source, tokens, nodes);
      expect(sources.isMixinApplicationSuperclass(ref(0, 10, 1)), isTrue);
    });

    test('is unknown without the syntax nodes or the tokens', () {
      load(source, tokens, const {});
      expect(sources.isMixinApplicationSuperclass(ref(0, 10, 1)), isNull);
      load(source, const [], nodes);
      expect(sources.isMixinApplicationSuperclass(ref(0, 10, 1)), isNull);
    });
  });

  group('isStatePairingReference', () {
    const source = '''
class _S extends State<Foo> {
  State<Foo> s = State<Foo>();
}
''';
    final tokens = [
      token(0, 0, 'class', 'keyword'),
      token(0, 6, '_S', 'class', modifiers: {'declaration'}),
      token(0, 9, 'extends', 'keyword'),
      token(0, 17, 'State', 'class'),
      token(0, 23, 'Foo', 'class'),
      token(1, 2, 'State', 'class'),
      token(1, 8, 'Foo', 'class'),
      token(1, 13, 's', 'variable', modifiers: {'declaration', 'instance'}),
      token(1, 17, 'State', 'class', modifiers: {'constructor'}),
      token(1, 23, 'Foo', 'class'),
    ];
    final nodes = {
      // Foo > <Foo> > State<Foo> > extends State<Foo> > class …
      at(0, 23): chain([
        range(0, 23, 0, 26),
        range(0, 22, 0, 27),
        range(0, 17, 0, 27),
        range(0, 9, 0, 27),
        range(0, 0, 2, 1),
      ]),
      // Foo > <Foo> > State<Foo> > State<Foo> s = State<Foo>(); > { … }
      at(1, 8): chain([
        range(1, 8, 1, 11),
        range(1, 7, 1, 12),
        range(1, 2, 1, 12),
        range(1, 2, 1, 30),
        range(0, 28, 2, 1),
      ]),
    };

    setUp(() => load(source, tokens, nodes));

    test('the type argument of State in an extends clause pairs', () {
      expect(sources.isStatePairingReference('Foo', ref(0, 23, 3)), isTrue);
      expect(sources.isStatePairingReference('Bar', ref(0, 23, 3)), isFalse);
    });

    test('a State<Foo> type annotation elsewhere is a real use', () {
      expect(sources.isStatePairingReference('Foo', ref(1, 8, 3)), isFalse);
    });
  });

  group('isExternalField', () {
    const source = '''
class Point extends Struct {
  external int x;
  int y = 0;
}
class Box({final int z}) {}
class Bag({final int z});
''';
    final tokens = [
      token(1, 2, 'external', 'keyword'),
      token(1, 11, 'int', 'class'),
      token(2, 2, 'int', 'class'),
      token(4, 11, 'final', 'keyword'),
      token(5, 11, 'final', 'keyword'),
    ];
    final file = range(0, 0, 6, 0);

    bool isExternal(Range type, int typeLine, Position name) =>
        sources.isExternalField(
          .new(
            uri: File(path).uri,
            path: path,
            symbol: .new(
              name: 'field',
              kind: .field,
              range: .new(start: name, end: name),
              selectionRange: .new(start: name, end: name),
            ),
            outline: .new(
              element: const .new(kind: .field, name: 'field'),
              range: type,
              codeRange: type,
              children: const [],
            ),
            container: 'Type',
            containerSymbol: .new(
              name: 'Type',
              kind: .class$,
              range: type,
              selectionRange: range(typeLine, 6, typeLine, 9),
            ),
            containerOutline: .new(
              element: const .new(kind: .class$, name: 'Type'),
              range: type,
              codeRange: type,
              children: const [],
            ),
            isEnumValue: false,
            isPreventInstantiationCtor: false,
          ),
        );

    final point = range(0, 0, 3, 1);

    test('reads the keyword of a field in the class body', () {
      // Dart 3.10 sends no node for the class body between the two.
      load(source, tokens, {
        at(1, 15): chain([
          range(1, 15, 1, 16),
          range(1, 2, 1, 17),
          point,
          file,
        ]),
        at(2, 6): chain([range(2, 6, 2, 11), range(2, 2, 2, 12), point, file]),
      });
      expect(isExternal(point, 0, at(1, 15)), isTrue);
      expect(isExternal(point, 0, at(2, 6)), isFalse);
    });

    test('is false for a declaring parameter', () {
      final box = range(4, 0, 4, 27);
      final bag = range(5, 0, 5, 25);
      load(source, tokens, {
        at(4, 21): chain([range(4, 11, 4, 22), range(4, 9, 4, 24), box, file]),
        at(5, 21): chain([range(5, 11, 5, 22), range(5, 9, 5, 24), bag, file]),
      });
      expect(isExternal(box, 4, at(4, 21)), isFalse);
      expect(isExternal(bag, 5, at(5, 21)), isFalse);
    });

    test('is true when the selection range is unknown', () {
      load(source, tokens, const {});
      expect(isExternal(point, 0, at(2, 6)), isTrue);
    });
  });
}
