/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/source/constructor_syntax.dart';
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:test/scaffolding.dart';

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

    check({
      for (final source in expected.keys)
        source: [
          for (final name in DartTokens.of(source).superConstructorNames)
            name.lexeme,
        ],
    }).deepEquals(expected);
  });

  test('`redirectionTargets` leaves out other assignments', () {
    const source = '''
class A {
  factory A() = p.B<C>.named;
  factory A.b() { (a, b) = c; return d; }
}
''';

    check([
      for (final names in DartTokens.of(source).redirectionTargets)
        [for (final name in names) name.lexeme],
    ]).deepEquals([
      ['p', 'B', 'C', 'named'],
    ]);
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

    check({
      for (final source in expected.keys)
        source: DartTokens.of(
          source,
        ).isConstructorNameAfter(source.indexOf('Mix')),
    }).deepEquals(expected);
  });
}
