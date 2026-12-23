/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:ciach_lints/src/avoid_partly_named_function_type_parameters.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AvoidPartlyNamedFunctionTypeParametersTest);
  });
}

@reflectiveTest
class AvoidPartlyNamedFunctionTypeParametersTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = AvoidPartlyNamedFunctionTypeParameters();
    super.setUp();
  }

  /// Checks that [code] gets one diagnostic on the parameter list
  /// [flagged].
  Future<void> assertFlags(String code, String flagged) =>
      assertDiagnostics(code, [lint(code.indexOf(flagged), flagged.length)]);

  Future<void> test_unnamedParameterBeforeNamedOne() async {
    await assertFlags(
      'typedef Callback = void Function(int, String name);\n',
      '(int, String name)',
    );
  }

  Future<void> test_namedParameterBeforeUnnamedOne() async {
    await assertFlags(
      'void f(void Function(int count, String) callback) {}\n',
      '(int count, String)',
    );
  }

  Future<void> test_optionalPositionalParameterWithoutName() async {
    await assertFlags(
      'typedef Callback = void Function(int count, [String]);\n',
      '(int count, [String])',
    );
  }

  Future<void> test_functionTypeInsideAnotherOne() async {
    await assertFlags(
      'typedef Callback = void Function(void Function(int, int b) inner);\n',
      '(int, int b)',
    );
  }

  Future<void> test_everyParameterNamedIsKept() async {
    await assertNoDiagnostics(
      'typedef Callback = void Function(int count, [String? name]);\n',
    );
  }

  Future<void> test_noParameterNamedIsKept() async {
    await assertNoDiagnostics(
      'typedef Callback = void Function(int, [String?]);\n',
    );
  }

  Future<void> test_unnamedPositionalAndNamedParametersAreKept() async {
    await assertNoDiagnostics(
      'typedef Callback = void Function(int, {required String name});\n',
    );
  }
}
