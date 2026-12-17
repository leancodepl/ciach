/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:ciach_lints/src/prefer_declaration_in_try.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferDeclarationInTryKeptTest);
  });
}

/// The declarations that `prefer_declaration_in_try` doesn't flag.
@reflectiveTest
class PreferDeclarationInTryKeptTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = PreferDeclarationInTry();
    super.setUp();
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
