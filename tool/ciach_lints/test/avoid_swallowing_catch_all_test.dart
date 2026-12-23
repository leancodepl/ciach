/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:ciach_lints/src/avoid_swallowing_catch_all.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AvoidSwallowingCatchAllTest);
  });
}

@reflectiveTest
class AvoidSwallowingCatchAllTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = AvoidSwallowingCatchAll();
    super.setUp();
  }

  /// Checks that the only diagnostic in [code] covers [flagged], which occurs
  /// once in it.
  Future<void> assertFlags(String code, String flagged) async {
    await assertDiagnostics(code, [
      lint(code.indexOf(flagged), flagged.length),
    ]);
  }

  Future<void> test_onObjectThatReturnsIsFlagged() async {
    await assertFlags('''
int? f(int Function() read) {
  try {
    return read();
  } on Object {
    return null;
  }
}
''', 'on Object');
  }

  Future<void> test_onObjectWithParametersIsFlaggedUpToTheParenthesis() async {
    await assertFlags(r'''
void f(void Function() run) {
  try {
    run();
  } on Object catch (e, st) {
    print('$e $st');
  }
}
''', 'on Object catch (e, st)');
  }

  Future<void> test_catchWithoutOnIsFlagged() async {
    await assertFlags('''
void f(void Function() run) {
  try {
    run();
  } catch (_) {}
}
''', 'catch (_)');
  }

  Future<void> test_throwInClosureOfCatchAllIsFlagged() async {
    await assertFlags(r'''
void f(void Function() run, void Function(void Function()) later) {
  try {
    run();
  } on Object catch (e) {
    later(() => throw ArgumentError('$e'));
  }
}
''', 'on Object catch (e)');
  }

  Future<void> test_throwInLocalFunctionOfCatchAllIsFlagged() async {
    await assertFlags(r'''
void f(void Function() run, void Function(void Function()) later) {
  try {
    run();
  } on Object catch (e) {
    void fail() {
      throw ArgumentError('$e');
    }

    later(fail);
  }
}
''', 'on Object catch (e)');
  }

  Future<void> test_catchAllWithACommentIsNotFlagged() async {
    await assertNoDiagnostics('''
Future<void> f(Future<void> Function() close) async {
  try {
    await close();
  } on Object {
    // Best effort: the process is killed next anyway.
  }
}
''');
  }

  Future<void> test_commentAfterTheCatchAllIsNotItsReason() async {
    await assertFlags('''
int? f(int Function() read) {
  try {
    return read();
  } on Object {
    return null;
  }
  // Unreachable.
}
''', 'on Object');
  }

  Future<void> test_catchAllThatRethrowsIsNotFlagged() async {
    await assertNoDiagnostics('''
void f(void Function() run) {
  try {
    run();
  } on Object catch (e) {
    if (e is! FormatException) {
      rethrow;
    }
  }
}
''');
  }

  Future<void> test_catchAllThatWrapsAndThrowsIsNotFlagged() async {
    await assertNoDiagnostics(r'''
void f(void Function() run) {
  try {
    run();
  } on Object catch (e) {
    throw ArgumentError('run failed: $e');
  }
}
''');
  }

  Future<void>
  test_catchAllThatCallsAFunctionReturningNeverIsNotFlagged() async {
    await assertNoDiagnostics('''
Never fail(Object error) => throw ArgumentError(error);

void f(void Function() run) {
  try {
    run();
  } on Object catch (e) {
    fail(e);
  }
}
''');
  }

  Future<void> test_onFormatExceptionIsNotFlagged() async {
    await assertNoDiagnostics('''
int? f(String text) {
  try {
    return int.parse(text);
  } on FormatException {
    return null;
  }
}
''');
  }

  Future<void> test_catchAllInLocalFunctionThatThrowsIsNotFlagged() async {
    await assertNoDiagnostics(r'''
void f(void Function() run) {
  void guarded() {
    try {
      run();
    } catch (e) {
      throw ArgumentError('$e');
    }
  }

  guarded();
}
''');
  }

  Future<void> test_unrelatedClassNamedObjectIsNotACatchAll() async {
    await assertNoDiagnostics('''
import 'dart:core' as core;

class Object {}

void f(void Function() run) {
  try {
    run();
  } on Object {
    core.print('caught');
  }
}
''');
  }
}
