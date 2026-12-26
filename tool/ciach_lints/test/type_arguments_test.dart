/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:checks/checks.dart';
import 'package:ciach_lints/src/avoid_empty_collection_fallback.dart';
import 'package:ciach_lints/src/type_arguments.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/flags.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(TypeArgumentsTest);
  });
}

/// Declarations that the snippets of the tests call.
const _declarations = '''
T pick<T>(T value) => value;
int length(String text) => text.length;
class Box<T> {
  Box(this.value);
  final T value;
}
class Plain {
  Plain([int? value]);
}
class A {
  const A(int value);
}
''';

@reflectiveTest
class TypeArgumentsTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    // `AnalysisRuleTest` needs a rule to set up, but these tests don't run
    // one.
    rule = AvoidEmptyCollectionFallback();
    super.setUp();
  }

  Future<void> test_parameterTypeOfArgumentsAndOtherNodes() async {
    const expected = {
      'final x = Plain([!1!]);': 'int?',
      'void show({Object? value}) {} void f() => show(value: [!1!]);':
          'Object?',
      'final x = pick<num>([!1!]);': 'num',
      // The argument of a call that infers its type arguments, and a node that
      // isn't an argument, have no parameter type.
      'final x = pick([!1!]);': null,
      'void show<T>({T? value}) {} void f() => show(value: [!1!]);': null,
      'final x = [!1!];': null,
    };
    check({
      for (final code in expected.keys)
        code: parameterTypeOf(
          await markedNode('$_declarations$code') as Expression,
        )?.getDisplayString(),
    }).deepEquals(expected);
  }

  Future<void>
  test_genericCallsWithoutTypeArgumentsAndAnnotationsInferThem() async {
    const expected = {
      'final int x = [!pick(1)!];': true,
      'final x = [!pick<int>(1)!];': false,
      "final x = [!length('a')!];": false,
      'final x = [!Box(1)!];': true,
      'final x = [!Box<int>(1)!];': false,
      'final x = [!Plain()!];': false,
      'final Box<int> x = [!.new(1)!];': true,
      'final Plain x = [!.new()!];': false,
      'class Child extends Plain { Child() : [!super(1)!]; }': false,
      'class C { C(); C.empty() : [!this()!]; }': false,
      // An annotation is taken to infer them.
      '[!@A(1)!]\nvoid f() {}': true,
    };
    check({
      for (final code in expected.keys)
        code: infersTypeArguments(await markedNode('$_declarations$code')),
    }).deepEquals(expected);
  }
}
