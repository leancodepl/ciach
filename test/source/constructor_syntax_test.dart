/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/source/constructor_syntax.dart';
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/declaration_tokens.dart';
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

  test(
    '`implicitSuperCallersIn` finds the classes with a primary constructor without a `super` call',
    () {
      const expected = {
        'class A() extends B;': [('A', 'B')],
        'class A(super.x) extends B {}': [('A', 'B')],
        'class const A<T extends C>.named() extends p.B<T> with M {}': [
          ('A', 'B'),
        ],
        '@D(1) final class A() extends B implements C {}': [('A', 'B')],
        'class A(int x) extends B { this : assert(x > 0); }': [('A', 'B')],
        'class A() extends B { this { super.f(); } }': [('A', 'B')],
        'class A() extends B { this : x = 1, super(); int x; }':
            <(String, String)>[],
        'class A() extends B { @D() this : super.named(); }':
            <(String, String)>[],
        'class A() implements B {}': <(String, String)>[],
        '@D(1) class A extends B { A(); }': <(String, String)>[],
        'class A<T extends C Function()> extends B {}': <(String, String)>[],
        'class A = B with M;': <(String, String)>[],
        // Unfinished code.
        'class A() extends': <(String, String)>[],
        'void f() {}': <(String, String)>[],
      };

      check({
        for (final source in expected.keys)
          source: [
            for (final (:subclass, :superclass) in implicitSuperCallersIn(
              DeclarationTokens.from(DartTokens.of(source).all.first),
            ))
              (subclass.lexeme, superclass.lexeme),
          ],
      }).deepEquals(expected);
    },
  );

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
}
