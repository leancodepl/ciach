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
    defineReflectiveTests(PreferDeclarationInTryKeptTest);
  });
}

/// The declarations that `prefer_declaration_in_try` doesn't flag.
@reflectiveTest
class PreferDeclarationInTryKeptTest() extends DeclarationInTryTest {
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

  Future<void> test_declarationWithCallAsValueIsNotFlagged() async {
    await assertNoDiagnostics('''
void f(int Function() read) {
  var value = read();
  try {
    value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''');
  }

  Future<void> test_variableUsedInTwoTryStatementsIsNotFlagged() async {
    await assertNoDiagnostics('''
void f(int Function() read) {
  int? value;
  try {
    value = read();
  } on FormatException {
    print('failed');
  }
  try {
    print(value);
  } finally {
    print('done');
  }
}
''');
  }
}
