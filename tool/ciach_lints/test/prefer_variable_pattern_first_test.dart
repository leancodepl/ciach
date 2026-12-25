/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:checks/checks.dart';
import 'package:ciach_lints/src/prefer_variable_pattern_first.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferVariablePatternFirstTest);
  });
}

@reflectiveTest
class PreferVariablePatternFirstTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = PreferVariablePatternFirst();
    super.setUp();
  }

  /// Checks that the pattern [flagged] in [code] is flagged with
  /// [replacement] in the correction, and that the fix turns [code] into
  /// [fixed], which compiles and leaves nothing for the lint to flag.
  Future<void> assertMoves(
    String code,
    String flagged, {
    required String replacement,
    required String fixed,
  }) async {
    await assertDiagnostics(code, [
      lint(
        code.indexOf(flagged),
        flagged.length,
        correctionContains: "'$replacement'",
      ),
    ]);
    check(
      await applyFixes(
        code,
        PreferVariablePatternFirst.code,
        MoveVariablePatternFirst.new,
      ),
    ).equals(fixed);
    final file = newFile('$testPackageLibPath/fixed.dart', fixed);
    check((await resolveFile(file.path)).diagnostics).isEmpty;
  }

  Future<void> test_relationalPatternBeforeVariable() async {
    await assertMoves(
      '''
void f(int n) {
  if (n case > 0 && final count) print(count);
}
''',
      '> 0 && final count',
      replacement: 'final count && > 0',
      fixed: '''
void f(int n) {
  if (n case final count && > 0) print(count);
}
''',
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
      replacement: 'final String name && != unknownPackage',
      fixed: '''
const unknownPackage = 'unknown';

String f(String package) => switch (package) {
  final String name && != unknownPackage => name,
  _ => 'none',
};
''',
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
      replacement: "var letter && 'a'",
      fixed: '''
void f(Object o) {
  if (o case var letter && 'a') print(letter);
}
''',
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
      replacement: 'final digit && > 0 && < 10',
      fixed: '''
void f(int n) {
  if (n case final digit && > 0 && < 10) print(digit);
}
''',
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
      replacement: 'final digit && > 0',
      fixed: '''
void f(int n) {
  if (n case final digit && > 0 && < 10) print(digit);
}
''',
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
      replacement: 'final path? && != unknownPackage',
      fixed: '''
const unknownPackage = 'unknown';

void f(String? package) {
  if (package case final path? && != unknownPackage) print(path.length);
}
''',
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
      replacement: 'final first && > 0',
      fixed: '''
void f(List<int>? numbers) {
  if (numbers case [final first && > 0]?) print(first);
}
''',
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
      replacement: 'final count? && > 0',
      fixed: '''
void f(Object o) {
  if (o case (final count? && > 0) as int?) print(count);
}
''',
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
