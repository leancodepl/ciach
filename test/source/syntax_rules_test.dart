/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Range;
import 'package:test/scaffolding.dart';

import '../support/parsed_file.dart';

void main() {
  /// Returns, for each of [sources], what [predicate] returns for the first
  /// reference to [name] in it.
  Map<String, bool> forReferenceIn(
    Iterable<String> sources,
    String name,
    bool Function(SourceIndex sources, Location ref) predicate,
  ) => {
    for (final source in sources)
      source: ParsedFile(
        source,
      ).let((file) => predicate(file.sources, file.reference(name))),
  };

  Outline outline(
    String name, {
    required Range range,
    Range? nameRange,
    List<Outline> children = const [],
  }) => .new(
    element: .new(kind: .field, name: name, range: nameRange),
    range: range,
    codeRange: nameRange ?? range,
    children: children,
  );

  /// Returns the declaration with the first [name] in [file], as a member of a
  /// type. Its code and its type are all of [file], and its kind is irrelevant
  /// to the checks.
  Candidate candidate(ParsedFile file, String name) {
    final all = file.sources.rangeBetween(file.path, 0, file.source.length);
    return .new(
      uri: file.uri,
      path: file.path,
      symbol: .new(
        name: name,
        kind: .field,
        range: all,
        selectionRange: file.reference(name).range,
      ),
      outline: outline(name, range: all),
      container: 'Type',
      containerOutline: outline('Type', range: all),
      isEnumValue: false,
      isPreventInstantiationCtor: false,
    );
  }

  test('`isPatternRef` is true for a type that heads a whole pattern', () {
    const expected = {
      'void f() { if (s case Circle()) {} }': true,
      'void f() { if (s case Circle(r: 1) when a) {} }': true,
      'void f() { if (s case Circle c) {} }': true,
      'void f() { switch (s) { case Circle(): break; } }': true,
      'void f() { final a = switch (s) { Circle() => 1, }; }': true,
      'void f() { if (s case final Circle c) {} }': false,
      'void f() { if (s case Circle() || Square()) {} }': false,
      'void f() { if (s case Box(of: Circle())) {} }': false,
      'void f() { if (s case (Circle())) {} }': false,
      'void f() { if (s case List<Circle>()) {} }': false,
      'void f() { if (s case Circle.unit) {} }': false,
      'void f() { final c = Circle(); }': false,
      'void f() { if (s is Circle) {} }': false,
      // The syntax is unknown after an error.
      'void f() { if (s case Circle()) { }': false,
    };
    check(
      forReferenceIn(
        expected.keys,
        'Circle',
        (sources, ref) => sources.isPatternRef(ref),
      ),
    ).deepEquals(expected);
  });

  test('`isDotValuesRef` is true for an enum name before `.values`', () {
    const expected = {
      'final a = Color.values.contains(x);': true,
      'final a = Color.red;': false,
      // The syntax is unknown after an error.
      'final a = Color..values ; }': true,
    };
    check(
      forReferenceIn(
        expected.keys,
        'Color',
        (sources, ref) => sources.isDotValuesRef(ref),
      ),
    ).deepEquals(expected);
  });

  test('`enumIteratesOwnValues` is true for `values` without a receiver', () {
    const expected = {
      'static bool any2(bool Function(Color) f) => values.any(f);': true,
      'static List<Color> get all => [...values];': true,
      'bool has(Object x) => Color.values.contains(x) || x.values;': false,
      'bool has(Object x) => Color.values.contains(x) || values.isEmpty;': true,
      // The syntax is unknown after an error.
      'int f() => Color..values ; }': true,
    };
    bool iterates(String member) {
      final file = ParsedFile('enum Color { red; $member }');
      file.sources.cacheSemanticTokens(file.path, [
        for (final values in 'values'.allMatches(file.source))
          file.token(
            'values',
            'property',
            after: file.source.substring(0, values.start),
          ),
      ]);
      return file.sources.enumIteratesOwnValues(candidate(file, 'Color'));
    }

    check({
      for (final member in expected.keys) member: iterates(member),
    }).deepEquals(expected);
  });

  test('`isRedirectingFactory` is true only for `factory A() = B`', () {
    final file = ParsedFile('''
class Foo {
  /// Doc.
  factory Foo.a() = Bar.named;
  factory Foo.b() => Bar();
  Foo.c() : this.a();
}
''');
    const expected = {'a': true, 'b': false, 'c': false};
    check({
      for (final name in expected.keys)
        name: file.sources.isRedirectingFactory(candidate(file, name)),
    }).deepEquals(expected);
  });

  test('`isFactory` reads the keyword, and is true for unknown syntax', () {
    const expected = {
      ('class Foo { factory Foo.a() = Bar; }', 'factory'): true,
      ('class Foo { factory Foo.a() = Bar; }', 'Foo.a'): true,
      ('class Foo { Foo.c() : this.a(); }', 'Foo.c'): false,
      ('class Foo { Foo.c() : this.a(; }', 'Foo.c'): true,
    };
    bool isFactory(String source, String start) {
      final file = ParsedFile(source);
      final position = file.positionOf(start);
      return file.sources.isFactory(
        file.path,
        outline(
          'Foo',
          range: .new(start: position, end: position),
        ),
      );
    }

    check({
      for (final (source, start) in expected.keys)
        (source, start): isFactory(source, start),
    }).deepEquals(expected);
  });

  test('`fieldsWithoutValue` tells which fields need a constructor', () {
    const expected = {
      'class C { int? x; }': [false],
      'class C { final int y, x; }': [true],
      'class C { static int? x; }': <bool>[],
      'class C { late final int x; }': <bool>[],
      'class C { int late, x; }': [false],
      'class C(final int x);': [true],
      'class C(final int y, var int x);': [false],
      // The syntax is unknown after an error.
      'class C { int? x; int y = (; }': [true],
    };
    List<bool> areFinal(String source) {
      final file = ParsedFile(source);
      final name = file.reference('x').range;
      final field = outline('x', range: name, nameRange: name);
      final type = outline('C', range: name, children: [field]);
      return [
        for (final (field: _, :isFinal) in file.sources.fieldsWithoutValue(
          file.path,
          type,
        ))
          isFinal,
      ];
    }

    check({
      for (final source in expected.keys) source: areFinal(source),
    }).deepEquals(expected);
  });

  test('`isStatic` is true for a static method, and false without tokens', () {
    final file = ParsedFile('class C { static void s() {} void i() {} }');
    Map<String, bool> areStatic() => {
      for (final name in ['s', 'i'])
        name: file.sources.isStatic(file.path, candidate(file, name).symbol),
    };

    check(areStatic()).deepEquals({'s': false, 'i': false});
    file.sources.cacheSemanticTokens(file.path, [
      file.token(
        's',
        'method',
        after: 'void ',
        modifiers: {'declaration', 'static'},
      ),
      file.token(
        'i',
        'method',
        after: '} void ',
        modifiers: {'declaration', 'instance'},
      ),
    ]);
    check(areStatic()).deepEquals({'s': true, 'i': false});
  });

  test('`isExternalField` is true only for an `external` field', () {
    final file = ParsedFile('''
class Point extends Struct {
  @Int32()
  external int one;
  external int two, three;
  external static int four;
  int external_ = 0;
}
class Box({final int five}) {}
class Bag({final int six});
''');
    const expected = {
      'one': true,
      'two': true,
      'three': true,
      'four': true,
      'external_': false,
      'five': false,
      'six': false,
    };
    check({
      for (final name in expected.keys)
        name: file.sources.isExternalField(candidate(file, name)),
    }).deepEquals(expected);
  });

  test('`isExternalField` is true in a file with an unclosed bracket', () {
    final file = ParsedFile('class A { int one = (; }');
    check(file.sources.isExternalField(candidate(file, 'one'))).isTrue;
  });

  test('`isDeclaredInTypeHeader` is true for a declaring parameter', () {
    const expected = {
      ('class Point(var int x) { int get sum => x; }', 'x'): true,
      ('class Point(var int x) { int get sum => x; }', 'sum'): false,
      ('class Point(var int x) { int ; }', 'x'): true,
    };
    check({
      for (final (source, name) in expected.keys)
        (source, name): ParsedFile(source).let(
          (file) => file.sources.isDeclaredInTypeHeader(candidate(file, name)),
        ),
    }).deepEquals(expected);
  });

  test('`isMixinApplicationSuperclass` finds the `A` of `class B = A`', () {
    const expected = {
      'class B = A /* c */ with M;': true,
      'class B = A<int> with M;': true,
      'class B = C with A;': false,
      'class B = C<A> with M;': false,
      'class B extends A with M {}': false,
      // The syntax is unknown after an error.
      'class B extends A with M {': true,
    };
    check(
      forReferenceIn(
        expected.keys,
        'A',
        (sources, ref) => sources.isMixinApplicationSuperclass(ref),
      ),
    ).deepEquals(expected);
  });
}
