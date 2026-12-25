/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:ciach_lints/src/prefer_variable_pattern_first.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';
import 'support/flags.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferVariablePatternFirstTest);
  });
}

@reflectiveTest
class PreferVariablePatternFirstTest() extends FixTest {
  @override
  void setUp() {
    rule = PreferVariablePatternFirst();
    super.setUp();
  }

  @override
  FixProducer get fix => MoveVariablePatternFirst.new;

  /// Checks that the pattern [flagged] in [code] is flagged with
  /// [replacement] in the correction, and that the fix replaces it.
  Future<void> assertMoves(
    String code,
    String flagged,
    String replacement,
  ) async {
    await assertFlags(code, flagged, correctionContains: "'$replacement'");
    await assertFix(code, code.replaceFirst(flagged, replacement));
  }

  Future<void> test_relationalPatternBeforeVariable() async {
    await assertMoves(
      '''
void f(int n) {
  if (n case > 0 && final count) print(count);
}
''',
      '> 0 && final count',
      'final count && > 0',
    );
  }

  Future<void> test_constantPatternBeforeTypedVariable() async {
    await assertMoves(
      '''
const unknownPackage = 'unknown';

String f(String package) => switch (package) {
  != unknownPackage && final String name => name,
  _ => 'none',
};
''',
      '!= unknownPackage && final String name',
      'final String name && != unknownPackage',
    );
  }

  Future<void> test_constantPatternBeforeVar() async {
    await assertMoves(
      '''
void f(Object o) {
  if (o case 'a' && var letter) print(letter);
}
''',
      "'a' && var letter",
      "var letter && 'a'",
    );
  }

  Future<void> test_severalTestsBeforeVariable() async {
    await assertMoves(
      '''
void f(int n) {
  if (n case > 0 && < 10 && final digit) print(digit);
}
''',
      '> 0 && < 10 && final digit',
      'final digit && > 0 && < 10',
    );
  }

  Future<void> test_testsOnBothSidesOfVariable() async {
    await assertMoves(
      '''
void f(int n) {
  if (n case > 0 && final digit && < 10) print(digit);
}
''',
      '> 0 && final digit',
      'final digit && > 0',
    );
  }

  Future<void> test_nullCheckMovesOntoTheVariable() async {
    await assertMoves(
      '''
const unknownPackage = 'unknown';

void f(String? package) {
  if (package case (!= unknownPackage && final path)?) print(path.length);
}
''',
      '(!= unknownPackage && final path)?',
      'final path? && != unknownPackage',
    );
  }

  Future<void> test_nullCheckOfAnotherPatternStays() async {
    await assertMoves(
      '''
void f(List<int>? numbers) {
  if (numbers case [> 0 && final first]?) print(first);
}
''',
      '> 0 && final first',
      'final first && > 0',
    );
  }

  Future<void> test_nullCheckInsideCastMovesOntoTheVariable() async {
    await assertMoves(
      '''
void f(Object o) {
  if (o case ((> 0 && final count)?) as int?) print(count);
}
''',
      '(> 0 && final count)?',
      'final count? && > 0',
    );
  }

  Future<void> test_testThatNarrowsTheTypeIsKept() async {
    await assertNoDiagnostics('''
void f(int? n) {
  if (n case != null && final count) print(count + 1);
}
''');
  }

  Future<void> test_variableOfANarrowerTypeIsKept() async {
    await assertNoDiagnostics('''
void f(num n) {
  if (n case > 0 && final int count) print(count);
}
''');
  }

  Future<void> test_variableFirstIsKept() async {
    await assertNoDiagnostics('''
void f(int n) {
  if (n case final count && > 0) print(count);
}
''');
  }

  Future<void> test_leftOperandThatBindsIsKept() async {
    await assertNoDiagnostics('''
void f(int n) {
  if (n case final count && final same) print(count + same);
}
''');
  }

  Future<void> test_typeTestBeforeVariableIsKept() async {
    await assertNoDiagnostics('''
void f(Object o) {
  if (o case int() && final number) print(number);
}
''');
  }

  Future<void> test_variableWithNullCheckIsKept() async {
    await assertNoDiagnostics('''
void f(int? n) {
  if (n case != 0 && final count?) print(count);
}
''');
  }
}
