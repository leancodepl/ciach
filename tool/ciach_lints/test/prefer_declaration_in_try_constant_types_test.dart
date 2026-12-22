/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/declaration_in_try.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferDeclarationInTryConstantTypesTest);
  });
}

/// The type of a variable that is declared with a constant and no type, when
/// the assigned value would give the variable another type.
@reflectiveTest
class PreferDeclarationInTryConstantTypesTest() extends DeclarationInTryTest {
  Future<void> test_typeThatTheValueTakesFromTheConstantIsWritten() async {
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
      replacements: ['final int value = …'],
      fixed: '''
T parse<T>(String text) => throw 0;

void f() {
  try {
    final int value = parse('1');
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_typeIsWrittenWithoutFinalForAVariableWrittenAgain() async {
    await assertFlags(
      '''
T parse<T>(String text) => throw 0;

void f() {
  var value = 0;
  try {
    value = parse('1');
    value++;
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['int value = …'],
      fixed: '''
T parse<T>(String text) => throw 0;

void f() {
  try {
    int value = parse('1');
    value++;
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_supertypeOfTheValueIsWritten() async {
    await assertFlags(
      '''
const num limit = 3;

void f(int Function() read) {
  var value = limit;
  try {
    value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['final num value = …'],
      fixed: '''
const num limit = 3;

void f(int Function() read) {
  try {
    final num value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_typeThatTheFileDoesNotImportIsImported() async {
    newFile('$testPackageLibPath/color.dart', 'enum Color { red }\n');
    newFile('$testPackageLibPath/colors.dart', '''
import 'color.dart';

const red = Color.red;
''');
    await assertFlags(
      '''
import 'package:test/colors.dart';

T parse<T>(String text) => throw 0;

void f() {
  var color = red;
  try {
    color = parse('red');
    print([color, red]);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['color'],
      replacements: ['final Color color = …'],
      fixed: '''
import 'package:test/color.dart';
import 'package:test/colors.dart';

T parse<T>(String text) => throw 0;

void f() {
  try {
    final Color color = parse('red');
    print([color, red]);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_privateTypeOfAnotherLibraryIsFlaggedWithoutFix() async {
    newFile('$testPackageLibPath/colors.dart', '''
class _Color {
  const _Color();
}

const red = _Color();
''');
    await assertFlags(
      '''
import 'package:test/colors.dart';

T parse<T>(String text) => throw 0;

void f() {
  var color = red;
  try {
    color = parse('red');
    print(color);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['color'],
      replacements: ['final color = …'],
      fixed: null,
    );
  }

  Future<void> test_typeWithTypeArgumentsIsFlaggedWithoutFix() async {
    await assertFlags(
      '''
const none = <String>[];

T parse<T>(String text) => throw 0;

void f() {
  var names = none;
  try {
    names = parse('a');
    print(names);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['names'],
      replacements: ['final names = …'],
      fixed: null,
    );
  }
}
