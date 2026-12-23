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
    defineReflectiveTests(PreferDeclarationInTryMovedTest);
  });
}

/// The declarations that `prefer_declaration_in_try` moves unchanged, because
/// no assignment in the `try` block can declare the variable.
@reflectiveTest
class PreferDeclarationInTryMovedTest() extends DeclarationInTryTest {
  Future<void> test_assignmentInsideIfMovesDeclaration() async {
    await assertFlags(
      '''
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
''',
      names: ['value'],
      replacements: ['int? value;'],
      fixed: '''
void f(bool ready, int Function() read) {
  try {
    int? value;
    if (ready) {
      value = read();
    }
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_readInTheFirstAssignmentMovesDeclaration() async {
    await assertFlags(
      '''
void f(int? Function(int?) read) {
  int? value;
  try {
    value = read(value);
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['int? value;'],
      fixed: '''
void f(int? Function(int?) read) {
  try {
    int? value;
    value = read(value);
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_declarationOfTwoVariablesMoves() async {
    await assertFlags(
      '''
void f(int Function() read) {
  int first, second;
  print('reading');
  try {
    print('started');
    first = read();
    second = read();
    print(first + second);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['first', 'second'],
      replacements: ['int first, second;', 'int first, second;'],
      fixed: '''
void f(int Function() read) {
  print('reading');
  try {
    print('started');
    int first, second;
    first = read();
    second = read();
    print(first + second);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_constantReadInTheTryMovesWithTheDeclaration() async {
    await assertFlags(
      '''
const start = 0;

void f(int Function() read) {
  var count = start;
  try {
    count += read();
    print(count);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['count'],
      replacements: ['var count = start;'],
      fixed: '''
const start = 0;

void f(int Function() read) {
  try {
    var count = start;
    count += read();
    print(count);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }
}
