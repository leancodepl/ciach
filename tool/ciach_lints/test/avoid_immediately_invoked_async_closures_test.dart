/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:ciach_lints/src/avoid_immediately_invoked_async_closures.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/flags.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AvoidImmediatelyInvokedAsyncClosuresTest);
  });
}

@reflectiveTest
class AvoidImmediatelyInvokedAsyncClosuresTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = AvoidImmediatelyInvokedAsyncClosures();
    super.setUp();
  }

  Future<void> test_calledAsyncClosureIsFlagged() async {
    await assertDiagnosticsInRanges('''
Future<int> f() => [!() async {
  return 1;
}()!];
''');
  }

  Future<void> test_calledAsyncClosureInUnawaitedIsFlagged() async {
    await assertDiagnosticsInRanges('''
import 'dart:async';

void f() {
  unawaited([!() async {}()!]);
}
''');
  }

  Future<void> test_parenthesizedClosureIsFlagged() async {
    await assertDiagnosticsInRanges('''
Future<int> f() => [!(() async => 1)()!];
''');
  }

  Future<void> test_closureCalledWithCallIsFlagged() async {
    await assertDiagnosticsInRanges('''
Future<int> f() => [!(() async => 1).call()!];
''');
  }

  Future<void> test_calledAsyncStarClosureIsFlagged() async {
    await assertDiagnosticsInRanges('''
Stream<int> f() => [!() async* {
  yield 1;
}()!];
''');
  }

  Future<void> test_calledClosureWithArgumentIsFlagged() async {
    await assertDiagnosticsInRanges('''
Future<int> f() => [!((int x) async => x)(1)!];
''');
  }

  Future<void> test_calledSyncClosureIsKept() async {
    await assertNoDiagnostics('''
int f() => (() => 1)();
Iterable<int> g() => () sync* {
  yield 1;
}();
''');
  }

  Future<void> test_passedAsyncClosureIsKept() async {
    await assertNoDiagnostics('''
void run(Future<void> Function() step) {}

void f() {
  run(() async {});
}
''');
  }

  Future<void> test_calledAsyncFunctionIsKept() async {
    await assertNoDiagnostics('''
Future<int> one() async => 1;

Future<int> f() {
  final step = () async => 1;
  return one().then((_) => step());
}
''');
  }
}
