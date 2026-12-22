/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/declaration_in_try.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferDeclarationInTryTest);
  });
}

@reflectiveTest
class PreferDeclarationInTryTest() extends DeclarationInTryTest {
  Future<void> test_typedDeclarationMovesWithoutItsType() async {
    await assertFlags(
      '''
int? f(String text) {
  final int value;
  try {
    value = int.parse(text);
    print(value);
  } on FormatException {
    return null;
  }
  return 0;
}
''',
      names: ['value'],
      replacements: ['final value = …'],
      fixed: '''
int? f(String text) {
  try {
    final value = int.parse(text);
    print(value);
  } on FormatException {
    return null;
  }
  return 0;
}
''',
    );
  }

  Future<void> test_nullableDeclarationInitializedToNullMoves() async {
    await assertFlags(
      '''
void f(String? Function() read) {
  String? text = null;
  try {
    text = read();
    print(text);
  } finally {
    print('done');
  }
}
''',
      names: ['text'],
      replacements: ['final text = …'],
      fixed: '''
void f(String? Function() read) {
  try {
    final text = read();
    print(text);
  } finally {
    print('done');
  }
}
''',
    );
  }

  Future<void> test_lateDeclarationMovesWithoutLate() async {
    await assertFlags(
      '''
void f(int Function() read) {
  late final int value;
  try {
    value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['final value = …'],
      fixed: '''
void f(int Function() read) {
  try {
    final value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_eachOfSeveralDeclarationsBeforeTheTryMoves() async {
    await assertFlags(
      '''
void f(int Function() read) {
  final int first;
  final int second;
  try {
    first = read();
    second = read();
    print(first + second);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['first', 'second'],
      replacements: ['final first = …', 'final second = …'],
      fixed: '''
void f(int Function() read) {
  try {
    final first = read();
    final second = read();
    print(first + second);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_declarationInSwitchCaseMoves() async {
    await assertFlags(
      '''
void f(int kind, int Function() read) {
  switch (kind) {
    case 0:
      final int value;
      try {
        value = read();
        print(value);
      } on FormatException {
        print('failed');
      }
  }
}
''',
      names: ['value'],
      replacements: ['final value = …'],
      fixed: '''
void f(int kind, int Function() read) {
  switch (kind) {
    case 0:
      try {
        final value = read();
        print(value);
      } on FormatException {
        print('failed');
      }
  }
}
''',
    );
  }

  Future<void> test_untypedDeclarationOfDynamicValueMovesWithoutType() async {
    await assertFlags(
      '''
void f(dynamic Function() read) {
  final value;
  try {
    value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['final value = …'],
      fixed: '''
void f(dynamic Function() read) {
  try {
    final value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_untypedDeclarationOfDynamicMapValueMoves() async {
    await assertFlags(
      '''
void f(Map<String, dynamic> json) {
  var value;
  try {
    value = json['a'];
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['final value = …'],
      fixed: '''
void f(Map<String, dynamic> json) {
  try {
    final value = json['a'];
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_untypedDeclarationOfTypedValueIsFlaggedWithoutFix() async {
    await assertFlags(
      '''
void f(int Function() read) {
  var value;
  try {
    value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['final value = …'],
      fixed: null,
    );
  }

  Future<void> test_declarationWithCommentIsFlaggedWithoutFix() async {
    await assertFlags(
      '''
void f(int Function() read) {
  // The value that was read.
  final int value;
  try {
    value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['final value = …'],
      fixed: null,
    );
  }

  Future<void> test_variableWrittenAgainMovesAsVar() async {
    await assertFlags(
      '''
void f(int Function() read) {
  int value;
  try {
    value = read();
    value = value + read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['var value = …'],
      fixed: '''
void f(int Function() read) {
  try {
    var value = read();
    value = value + read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_variableIncrementedMovesAsVar() async {
    await assertFlags(
      '''
void f(int Function() read) {
  int value;
  try {
    value = read();
    value++;
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['var value = …'],
      fixed: '''
void f(int Function() read) {
  try {
    var value = read();
    value++;
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_variableAssignedByPatternMovesAsVar() async {
    await assertFlags(
      '''
void f((int, int) Function() read) {
  int value;
  try {
    value = 0;
    (value, _) = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['var value = …'],
      fixed: '''
void f((int, int) Function() read) {
  try {
    var value = 0;
    (value, _) = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_variableWrittenAgainKeepsTypeThatVarWouldNotInfer() async {
    await assertFlags(
      '''
void f(List<int> Function() read) {
  int? value;
  try {
    value = 0;
    for (value in read()) {
      print(value);
    }
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['int? value = …'],
      fixed: '''
void f(List<int> Function() read) {
  try {
    int? value = 0;
    for (value in read()) {
      print(value);
    }
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_declarationMovesPastStatementBeforeTheTry() async {
    await assertFlags(
      '''
void f(int Function() read) {
  int value;
  print('reading');
  try {
    value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['final value = …'],
      fixed: '''
void f(int Function() read) {
  print('reading');
  try {
    final value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_declarationWithConstantMovesWithoutIt() async {
    await assertFlags(
      '''
void f(int Function() read) {
  var value = 0;
  try {
    value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['final value = …'],
      fixed: '''
void f(int Function() read) {
  try {
    final value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void>
  test_valueThatTakesItsTypeFromTheConstantIsFlaggedWithoutFix() async {
    await assertFlags(
      '''
T parse<T>(String text) => throw 0;

void f() {
  var value = 0;
  try {
    value = parse('1');
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['final value = …'],
      fixed: null,
    );
  }
}
