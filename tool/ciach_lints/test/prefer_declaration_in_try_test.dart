/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:ciach_lints/src/prefer_declaration_in_try.dart';
import 'package:test/test.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferDeclarationInTryTest);
  });
}

@reflectiveTest
class PreferDeclarationInTryTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = PreferDeclarationInTry();
    super.setUp();
  }

  /// Checks that the declarations of [names] in [code] are flagged, in that
  /// order, with the [replacements] as the suggestions, and that the fix
  /// turns [code] into [fixed], which compiles with no diagnostics. With
  /// [fixed] `null`, checks that the fix edits nothing.
  Future<void> assertFlags(
    String code, {
    required List<String> names,
    required List<String> replacements,
    required String? fixed,
  }) async {
    await assertDiagnostics(code, [
      for (final (index, name) in names.indexed)
        lint(
          code.indexOf(RegExp('\\b$name;|\\b$name = null;')),
          name.length,
          messageContainsAll: ["'${replacements[index]}'"],
        ),
    ]);
    expect(
      await applyFixes(
        code,
        PreferDeclarationInTry.code,
        MoveDeclarationIntoTry.new,
      ),
      fixed,
    );
    if (fixed != null) {
      final file = newFile('$testPackageLibPath/fixed.dart', fixed);
      expect((await resolveFile(file.path)).diagnostics, isEmpty);
    }
  }

  Future<void> test_typedDeclarationMovesWithItsType() async {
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
      replacements: ['final int value = …'],
      fixed: '''
int? f(String text) {
  try {
    final int value = int.parse(text);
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
      replacements: ['final String? text = …'],
      fixed: '''
void f(String? Function() read) {
  try {
    final String? text = read();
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
      replacements: ['final int value = …'],
      fixed: '''
void f(int Function() read) {
  try {
    final int value = read();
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
      replacements: ['final int first = …', 'final int second = …'],
      fixed: '''
void f(int Function() read) {
  try {
    final int first = read();
    final int second = read();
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
      replacements: ['final int value = …'],
      fixed: '''
void f(int kind, int Function() read) {
  switch (kind) {
    case 0:
      try {
        final int value = read();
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
      replacements: ['final int value = …'],
      fixed: null,
    );
  }

  Future<void> test_variableReadAfterTheTryIsNotFlagged() async {
    await assertNoDiagnostics('''
int f(int Function() read) {
  int value;
  try {
    value = read();
  } on FormatException {
    value = 0;
  }
  return value;
}
''');
  }

  Future<void> test_variableReadInCatchIsNotFlagged() async {
    await assertNoDiagnostics('''
void f(int Function() read) {
  int? value;
  try {
    value = read();
    print(value);
  } on FormatException {
    print(value);
  }
}
''');
  }

  Future<void> test_variableReadInFinallyIsNotFlagged() async {
    await assertNoDiagnostics('''
void f(int Function() read) {
  int? value;
  try {
    value = read();
  } finally {
    print(value);
  }
}
''');
  }

  Future<void> test_variableAssignedTwiceIsNotFlagged() async {
    await assertNoDiagnostics('''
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
''');
  }

  Future<void> test_variableIncrementedAfterAssignmentIsNotFlagged() async {
    await assertNoDiagnostics('''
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
''');
  }

  Future<void> test_variableAssignedByPatternIsNotFlagged() async {
    await assertNoDiagnostics('''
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
''');
  }

  Future<void> test_variableAssignedByForInIsNotFlagged() async {
    await assertNoDiagnostics('''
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
''');
  }

  Future<void> test_assignmentInsideIfIsNotFlagged() async {
    await assertNoDiagnostics('''
void f(bool ready, int Function() read) {
  int? value;
  try {
    if (ready) {
      value = read();
    }
    print(value);
  } on FormatException {
    print('failed');
  }
}
''');
  }

  Future<void> test_readBeforeTheAssignmentIsNotFlagged() async {
    await assertNoDiagnostics('''
void f(int? Function(int?) read) {
  int? value;
  try {
    value = read(value);
    print(value);
  } on FormatException {
    print('failed');
  }
}
''');
  }

  Future<void> test_declarationWithValueIsNotFlagged() async {
    await assertNoDiagnostics('''
void f(int Function() read) {
  var value = 0;
  try {
    value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''');
  }

  Future<void> test_declarationOfTwoVariablesIsNotFlagged() async {
    await assertNoDiagnostics('''
void f(int Function() read) {
  int first, second;
  try {
    first = read();
    second = read();
    print(first + second);
  } on FormatException {
    print('failed');
  }
}
''');
  }

  Future<void> test_statementBetweenDeclarationAndTryIsNotFlagged() async {
    await assertNoDiagnostics('''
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
''');
  }
}
