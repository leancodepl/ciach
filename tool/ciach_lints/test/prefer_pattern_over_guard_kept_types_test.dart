/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

/// Tests that stay in the `when` clause because the pattern would give the
/// variable a type that the rest of the code doesn't accept.
library;

import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/pattern_over_guard.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferPatternOverGuardKeptTypesTest);
  });
}

@reflectiveTest
class PreferPatternOverGuardKeptTypesTest() extends PatternOverGuardTest {
  Future<void> test_typeTestOfAssignedVariable() async {
    await assertKeeps('''
void f(Object o) {
  if (o case var v when v is int) {
    print(v);
    v = 'a';
    print(v);
  }
}
''');
  }

  Future<void> test_nullTestOfAssignedVariable() async {
    await assertKeeps('''
void f(int? n) {
  if (n case var v when v != null) {
    print(v);
    v = null;
    print(v);
  }
}
''');
  }

  Future<void> test_typeTestOfVariableThatAPatternAssigns() async {
    await assertKeeps('''
void f(Object o) {
  if (o case var v when v is int) {
    print(v);
    (v, _) = ('a', 1);
    print(v);
  }
}
''');
  }

  Future<void> test_comparisonOfAssignedVariable() async {
    await assertMoves(
      '''
void f(int n) {
  if (n case var v when v > 0) {
    v = 2;
    print(v);
  }
}
''',
      'when v > 0',
      replacement: 'var v && > 0',
      fixed: '''
void f(int n) {
  if (n case var v && > 0) {
    v = 2;
    print(v);
  }
}
''',
    );
  }

  /// `v` stays an `A` after `v is B`, as `B` isn't a subtype of `A`.
  Future<void> test_testOfUnrelatedType() async {
    await assertKeeps('''
class A {
  void a() {}
}

class B {}

void f(A o) {
  if (o case final v when v is B) v.a();
}
''');
  }

  Future<void> test_typeTestOfVariableThatCasesShare() async {
    await assertKeeps('''
void f(List<Object> list) {
  switch (list) {
    case [final v] when v is int:
    case [final v, _]:
      print(v);
  }
}
''');
  }

  Future<void> test_nullTestOfVariableThatCasesShare() async {
    await assertKeeps('''
void f(List<int?> list) {
  switch (list) {
    case [final v] when v != null:
    case [final v, _]:
      print(v);
  }
}
''');
  }

  Future<void> test_comparisonOfVariableThatCasesShare() async {
    await assertMoves(
      '''
void f(List<int> list) {
  switch (list) {
    case [final v] when v > 0:
    case [final v, _]:
      print(v);
  }
}
''',
      'when v > 0',
      replacement: '[final v && > 0]',
      fixed: '''
void f(List<int> list) {
  switch (list) {
    case [final v && > 0]:
    case [final v, _]:
      print(v);
  }
}
''',
    );
  }
}
