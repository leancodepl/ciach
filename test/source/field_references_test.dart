/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/source/field_references.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:test/scaffolding.dart';

import '../support/analysis_server.dart';

/// Reads the references to a field as the analysis server sees them.
void main() {
  late AnalysisServer server;

  setUpAll(() async => server = await .start());

  /// Returns, for each reference to the field `x` of the class `A` in which
  /// [members] are, in source order, whether it sets, copies or reads it.
  Future<List<String>> usesIn(String members) async {
    final file = await server.open('class A { int? x; $members }');
    final SourceIndex(:setsField, :copiesField, :maySetOrCopyField) =
        file.sources;
    final refs = await server.references(file, file.positionOf('x'));
    final setters = refs.where(setsField).toSet();
    // `maySetOrCopyField` may accept a read, but never refuses a set or a copy.
    check(
      refs.where((ref) => setters.contains(ref) || copiesField(ref, setters)),
      because: members,
    ).every(.it()..has('maySetOrCopyField', maySetOrCopyField).isTrue);
    return [
      for (final ref in refs)
        switch ((setters.contains(ref), copiesField(ref, setters))) {
          (true, _) => 'set',
          (_, true) => 'copy',
          _ => 'read',
        },
    ];
  }

  /// Checks [usesIn] for the members in the keys of [expected].
  Future<void> checkUses(Map<String, List<String>> expected) async => check({
    for (final members in expected.keys) members: await usesIn(members),
  }).deepEquals(expected);

  test('tells which forms in a constructor only set the field', () async {
    await checkUses(const {
      'A(this.x);': ['set'],
      'A({this.x = 1});': ['set'],
      'A({required this.x});': ['set'],
      'A(int v) : x = v;': ['set'],
      'A(int v) : this.x = v;': ['set'],
      'A(this.x) : assert(x != 1);': ['set', 'read'],
      'A({this.x}); A.b() : this(x: 1);': ['set', 'set'],
      'A({this.x}); factory A.b() = A;': ['set'],
    });
  });

  test('tells which assignments only set the field', () async {
    await checkUses(const {
      'void f() { x = 1; }': ['set'],
      'void f() { this.x = 1; }': ['set'],
      'void f(A a) { a.x = 1; }': ['set'],
      'void f(A? a) { a?.x = 1; }': ['set'],
      'void f(List<A> a) { a[0].x = 1; }': ['set'],
      'void f() { x\n    = 1; }': ['set'],
      'void f(A a) { a..x = 1; }': ['set'],
      'void f(A? a) { a?..x = 1..toString(); }': ['set'],
      'void f(bool b) { if (b) x = 1; }': ['set'],
      'int f() => x = 1;': ['read'],
      'void f() { print(x = 1); }': ['read'],
      'void f(int y) { y = x = 1; }': ['read'],
      'void f() { x ??= 1; }': ['read'],
      'bool f() => x == 1;': ['read'],
      'void f() { x; }': ['read'],
    });
  });

  test('tells which compound assignments only set the field', () async {
    const operators = [
      '+=', '-=', '*=', '~/=', '%=', '&=', '|=', '^=', '<<=', '>>=', '>>>=', //
    ];

    await checkUses({
      for (final o in operators) 'void f() { x $o 1; }': ['set'],
    });
  });

  test('tells which increments and decrements only set the field', () async {
    await checkUses(const {
      'void f() { x++; }': ['set'],
      'void f() { x--; }': ['set'],
      'void f() { ++x; }': ['set'],
      'void f(A a) { --a.x; }': ['set'],
      'void f(A a) { a.x++; }': ['set'],
      'void f() { print(x++); }': ['read'],
      'void f() { print(++x); }': ['read'],
      'int f() => x--;': ['read'],
      'void f() { -x; }': ['read'],
    });
  });

  test('tells which values copy the field into itself', () async {
    const constructor = 'A({this.x, int? y});';
    const expected = {
      'A f() => A(x: x);': ['set', 'copy'],
      'A f() => A(x: this.x);': ['set', 'copy'],
      'A f({int? x}) => A(x: x ?? this.x);': ['set', 'copy'],
      'A f({int? x, int? y}) => A(x: x ?? y ?? this.x);': ['set', 'copy'],
      'A f(int? v) => A(x: v == null ? this.x : v);': ['set', 'copy'],
      'A f(int? v) => A(x: v != null ? v : this.x);': ['set', 'copy'],
      'A f(int? v) => A(x: (v ?? this.x));': ['set', 'read'],
      'A f() => A(x: this.x ?? 1);': ['set', 'read'],
      'A f() => A(x: x! + 1);': ['set', 'read'],
      'A f() => A(x: x == null ? 1 : 2);': ['set', 'read'],
      'A f() => A(y: this.x);': ['read'],
      'A f() => A(x: 1, y: x);': ['set', 'read'],
      'A f() => A(x: g(this.x)); int? g(int? v) => v;': ['set', 'read'],
      'A f() => A(x: g(x: this.x)); int? g({int? x}) => x;': ['set', 'read'],
    };

    await checkUses({
      for (final MapEntry(key: f, value: uses) in expected.entries)
        '$constructor $f': ['set', ...uses],
    });
  });

  test('tells which assigned values copy the field into itself', () async {
    await checkUses(const {
      'A.of(A a) : x = a.x;': ['set', 'copy'],
      'void f(A a) { x = a.x; }': ['set', 'copy'],
      'void f(A a) { a.x = x; }': ['set', 'copy'],
      'void f(A a) { a..x = x; }': ['set', 'copy'],
      'void f(A a) { x = a.x! + 1; }': ['set', 'read'],
      'void f(A a) { print(x = a.x); }': ['read', 'read'],
      'int? y; void f(A a) { y = a.x; }': ['read'],
    });
  });

  test(
    'counts a pattern, a positional argument and a getter as reads',
    () async {
      await checkUses(const {
        'int? f(A a) { final A(:x) = a; return x; }': ['read'],
        'int? f(A a) { final A(x: y) = a; return y; }': ['read'],
        'A(this.x); A f() => A(x);': ['set', 'read'],
        'int? get y => x;': ['read'],
        r"String f() => '$x';": ['read'],
      });
    },
  );
}
