/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/declaration_tokens.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('`splitAtCommas` splits only at the commas of the list itself', () {
    const expected = {
      'f(1, g(2, 3), [4, 5]);': ['1', 'g(2, 3)', '[4, 5]'],
      'f(a, );': ['a'],
      'f();': <String>[],
      r"f('${a},${b}', c);": [r"'${a},${b}'", 'c'],
      'f(a < b, c > d);': ['a < b', 'c > d'],
      'f(a<b, c>(d));': ['a<b, c>(d)'],
      'f(<int, int>{}, 1);': ['<int, int>{}', '1'],
      'f(a << b, c >> d);': ['a << b', 'c >> d'],
      'f(a << 1, a >> 1);': ['a << 1', 'a >> 1'],
      'f(a < b ? c : d, e > f);': ['a < b ? c : d', 'e > f'],
      'f(a < b && c > d, e);': ['a < b && c > d', 'e'],
    };
    check({
      for (final source in expected.keys)
        source: [
          for (final TokenRange(:first, :last) in splitAtCommas(
            DartTokens.of(source).at(1)!.inside,
            areExpressions: true,
          ))
            source.substring(first.offset, last.end),
        ],
    }).deepEquals(expected);
  });

  test('`DeclarationTokens.from` ends each member at its `;` or its body', () {
    const members = [
      'int a = 1, b = 2;',
      'final m = <int, int>{1: 2};',
      'final s = switch (a) { _ => 1 };',
      'final f = () { return 1; };',
      'A() : m = {}, n = <int>{} { print(1); }',
      'A.b() : m = {};',
      'A.d(int? i) : a = i! { print(1); }',
      'factory A.c() = B<int>.c;',
      'void operator []=(int i, int v) { }',
      'bool operator <(A other) => true;',
      '@C({1}) Map<int, String> g() async { }',
      '@C (int, int) h() => (1, 2);',
    ];
    final source = 'class A { ${members.join(' ')} }';
    final body = DartTokens.of(source).at(source.indexOf('{'))!;
    check([
      for (final DeclarationTokens(:range) in DeclarationTokens.from(
        body.inside,
      ))
        source.substring(range.first.offset, range.last.end),
    ]).deepEquals(members);
  });
}
