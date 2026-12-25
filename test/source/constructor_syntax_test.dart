/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/source/constructor_syntax.dart';
import 'package:ciach/src/source/dart_syntax.dart';
import 'package:test/test.dart';

void main() {
  test('`superConstructorNames` finds the calls in every constructor', () {
    const expected = {
      'class A extends B { A() : super.named(); }': ['named'],
      'class A extends B { A() : super(); }': <String>[],
      'class A(int x) extends B { this : super.named(x); }': ['named'],
      'enum E { a; const E() : super.named(); }': ['named'],
      'class A extends B { void f() { super.g(); } }': <String>[],
      "const a = 'A() : super.named();';": <String>[],
    };

    expect({
      for (final source in expected.keys)
        source: [
          for (final name in parseDart(source).unit.superConstructorNames)
            name.lexeme,
        ],
    }, expected);
  });

  test('`redirectionTargets` leaves out other assignments', () {
    const source = '''
class A {
  factory A() = p.B<C>.named;
  factory A.b() { (a, b) = c; return d; }
}
''';

    expect(
      [
        for (final names in parseDart(source).unit.redirectionTargets)
          [for (final name in names) name.lexeme],
      ],
      [
        ['p', 'B', 'C', 'named'],
      ],
    );
  });

  test('`isConstructorNameAfter` reads past type arguments', () {
    const expected = {
      'final a = Mix.named();': true,
      'final a = Mix<List<int>, (int, {int b})>.named();': true,
      'final a = Mix /* a */ .named();': true,
      'final a = Mix();': false,
      'final a = Mix<int>();': false,
      'final a = Mix < b;': false,
    };

    expect({
      for (final source in expected.keys)
        source: parseDart(
          source,
        ).unit.isConstructorNameAfter(source.indexOf('Mix')),
    }, expected);
  });
}
