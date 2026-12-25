/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/pattern_over_guard.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferPatternOverGuardTest);
  });
}

@reflectiveTest
class PreferPatternOverGuardTest() extends PatternOverGuardTest {
  Future<void> test_typeTest() async {
    await assertMoves(
      r'''
String f(Object o) => switch (o) {
  final v when v is int => 'int $v',
  _ => 'other',
};
''',
      'final v when v is int',
      'final int v',
    );
  }

  Future<void> test_typeTestOfVar() async {
    await assertMoves(
      '''
void f(Object o) {
  if (o case var v when v is String) print(v);
}
''',
      'var v when v is String',
      'String v',
    );
  }

  Future<void> test_typeTestReplacesType() async {
    await assertMoves(
      '''
void f(Object o) {
  if (o case final num v when v is int) print(v);
}
''',
      'final num v when v is int',
      'final int v',
    );
  }

  Future<void> test_nullTest() async {
    await assertMoves(
      '''
void f(Map<String, int> m) {
  if (m['k'] case final v when v != null) print(v);
}
''',
      'final v when v != null',
      'final v?',
    );
  }

  Future<void> test_nullTestWithNullFirst() async {
    await assertMoves(
      '''
void f(Map<String, int> m) {
  if (m['k'] case final v when null != v) print(v);
}
''',
      'final v when null != v',
      'final v?',
    );
  }

  Future<void> test_nullTestOfShorthandField() async {
    await assertMoves(
      '''
void f(Token t) {
  if (t case Token(:final text) when text != null) print(text);
}
''',
      'Token(:final text) when text != null',
      'Token(:final text?)',
    );
  }

  Future<void> test_comparisonOfReadVariable() async {
    await assertMoves(
      '''
void f(int n) {
  if (n case final count when count > 0) print(count);
}
''',
      'final count when count > 0',
      'final count && > 0',
    );
  }

  Future<void> test_comparisonOfUnreadVariable() async {
    await assertMoves(
      '''
void f(int n) {
  if (n case final count when count >= 2) print('many');
}
''',
      'final count when count >= 2',
      '>= 2',
    );
  }

  Future<void> test_comparisonOfUnreadTypedVariableKeepsTheType() async {
    await assertMoves(
      '''
void f(Object o) {
  if (o case final int v when v > 0) print('positive');
}
''',
      'final int v when v > 0',
      'int() && > 0',
    );
  }

  Future<void> test_comparisonOfUnreadVariableOfTheMatchedType() async {
    await assertMoves(
      '''
void f(int n) {
  if (n case final int v when v > 0) print('positive');
}
''',
      'final int v when v > 0',
      '> 0',
    );
  }

  Future<void> test_comparisonOfPositionalRecordField() async {
    await assertMoves(
      '''
void f((int, int) pair) {
  if (pair case (final a, final b) when a > 0) print(b);
}
''',
      '(final a, final b) when a > 0',
      '(> 0, final b)',
    );
  }

  Future<void> test_comparisonWithConstantFirst() async {
    await assertMoves(
      '''
void f(int n) {
  if (n case final count when 0 < count) print('some');
}
''',
      'final count when 0 < count',
      '> 0',
    );
  }

  Future<void> test_comparisonWithNegativeNumber() async {
    await assertMoves(
      '''
void f(int n) {
  if (n case final count when count != -1) print(count);
}
''',
      'final count when count != -1',
      'final count && != -1',
    );
  }

  Future<void> test_comparisonOfShorthandField() async {
    await assertMoves(
      '''
const limit = 3;

void f(Token t) {
  if (t case Token(:final text) when text == 'x') print(limit);
}
''',
      "Token(:final text) when text == 'x'",
      "Token(text: 'x')",
    );
  }

  Future<void> test_equalityWithEnumValue() async {
    await assertMoves(
      '''
bool f(Token t) => switch (t) {
  Token(:final kind) when kind == .a => true,
  _ => false,
};
''',
      'Token(:final kind) when kind == .a',
      'Token(kind: .a)',
    );
  }

  Future<void> test_equalityWithConstant() async {
    await assertMoves(
      '''
const limit = 3;

bool f(int n) => switch (n) {
  final v when v == limit => true,
  _ => false,
};
''',
      'final v when v == limit',
      'limit',
    );
  }

  Future<void> test_boolVariable() async {
    await assertMoves(
      '''
int f(Token t) => switch (t) {
  Token(:final flag) when flag => 1,
  _ => 0,
};
''',
      'Token(:final flag) when flag',
      'Token(flag: true)',
    );
  }

  Future<void> test_negatedBoolVariable() async {
    await assertMoves(
      '''
int f(Token t) => switch (t) {
  Token(:final flag) when !flag => 1,
  _ => 0,
};
''',
      'Token(:final flag) when !flag',
      'Token(flag: false)',
    );
  }

  Future<void> test_testOfCastVariable() async {
    await assertMoves(
      '''
void f(Object o) {
  if (o case final v as int when v > 0) print(v);
}
''',
      'final v as int when v > 0',
      'final v as int && > 0',
    );
  }

  Future<void> test_comparisonOfReadNullCheckedVariable() async {
    await assertMoves(
      '''
const unknown = '';

String? f(String? s) => switch (s) {
  final path? when path != unknown => path,
  _ => null,
};
''',
      'final path? when path != unknown',
      'final path? && != unknown',
    );
  }

  Future<void> test_comparisonOfUnreadNullCheckedVariable() async {
    await assertMoves(
      '''
void f(int? n) {
  if (n case final v? when v > 0) print('positive');
}
''',
      'final v? when v > 0',
      '(> 0)?',
    );
  }

  Future<void> test_comparisonOfReadNullCheckedField() async {
    await assertMoves(
      '''
void f(Token t) {
  if (t case Token(:final text?) when text != 'x') print(text);
}
''',
      "Token(:final text?) when text != 'x'",
      "Token(text: final text? && != 'x')",
    );
  }

  Future<void> test_comparisonOfUnreadNullCheckedField() async {
    await assertMoves(
      '''
void f(Token t) {
  if (t case Token(:final text?) when text != 'x') print('not x');
}
''',
      "Token(:final text?) when text != 'x'",
      "Token(text: (!= 'x')?)",
    );
  }

  Future<void> test_memberTest() async {
    await assertKeeps('''
void f(List<int> xs) {
  if (xs case final v when v.isNotEmpty) print(v);
}
''');
  }

  Future<void> test_negatedTypeTest() async {
    await assertKeeps('''
void f(Object o) {
  if (o case final v when v is! int) print(v);
}
''');
  }

  Future<void> test_variableFromOutside() async {
    await assertKeeps('''
void f(Object o, Object other) {
  if (o case final v when other is int) print(v);
}
''');
  }

  Future<void> test_comparisonWithVariable() async {
    await assertKeeps('''
void f(int n, int limit) {
  if (n case final v when v > limit) print(v);
}
''');
  }

  Future<void> test_equalityOfReadVariable() async {
    await assertKeeps('''
String f(Token t) => switch (t) {
  Token(:final kind) when kind == Kind.a => kind.name,
  _ => '',
};
''');
  }

  Future<void> test_boolOfReadVariable() async {
    await assertKeeps('''
bool f(Token t) => switch (t) {
  Token(:final flag) when flag => flag,
  _ => false,
};
''');
  }
}
