/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:ciach_lints/src/prefer_min_max.dart';
import 'package:test/test.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferMinMaxTest);
  });
}

const _import = "import 'dart:math';\n\n";

/// The import of `dart:math` and a use of it, so that the import is used
/// before and after the fix.
const _imported = '${_import}final tau = 2 * pi;\n';

@reflectiveTest
class PreferMinMaxTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = PreferMinMax();
    super.setUp();
  }

  /// Checks that [flagged] in [code] is flagged with [replacement] as the
  /// suggestion, and that the fix replaces it, adding the import of
  /// `dart:math` when [addsImport]. The fixed code must compile with no
  /// diagnostics.
  Future<void> assertReplaces(
    String code,
    String flagged,
    String replacement, {
    bool addsImport = false,
  }) async {
    await assertDiagnostics(code, [
      lint(
        code.indexOf(flagged),
        flagged.length,
        messageContainsAll: ["'$replacement'"],
      ),
    ]);
    final fixed =
        '${addsImport ? _import : ''}${code.replaceFirst(flagged, replacement)}';
    expect(
      await applyFixes(code, PreferMinMax.code, ReplaceWithMinMax.new),
      fixed,
    );
    final file = newFile('$testPackageLibPath/fixed.dart', fixed);
    expect((await resolveFile(file.path)).diagnostics, isEmpty);
  }

  Future<void> test_smallerOfTwoNamesBecomesMinAndImportsDartMath() async {
    await assertReplaces(
      'int f(int a, int b) => a < b ? a : b;\n',
      'a < b ? a : b',
      'min(a, b)',
      addsImport: true,
    );
  }

  Future<void> test_lessOrEqualBecomesMin() async {
    await assertReplaces(
      '${_imported}int f(int a, int b) => a <= b ? a : b;\n',
      'a <= b ? a : b',
      'min(a, b)',
    );
  }

  Future<void> test_greaterThatPicksTheRightOperandBecomesMin() async {
    await assertReplaces(
      '${_imported}int f(int a, int b) => a > b ? b : a;\n',
      'a > b ? b : a',
      'min(a, b)',
    );
  }

  Future<void> test_largerOfTwoNamesBecomesMax() async {
    await assertReplaces(
      '${_imported}int f(int a, int b) => a >= b ? a : b;\n',
      'a >= b ? a : b',
      'max(a, b)',
    );
  }

  Future<void> test_lessThatPicksTheRightOperandBecomesMax() async {
    await assertReplaces(
      '${_imported}int f(int a, int b) => a < b ? b : a;\n',
      'a < b ? b : a',
      'max(a, b)',
    );
  }

  Future<void> test_nameChainAndLiteralBecomeArguments() async {
    await assertReplaces(
      '${_imported}int f(List<int> xs) => xs.length > 3 ? 3 : xs.length;\n',
      'xs.length > 3 ? 3 : xs.length',
      'min(xs.length, 3)',
    );
  }

  Future<void> test_prefixedImportGivesThePrefix() async {
    await assertReplaces(
      '''
import 'dart:math' as math;

final tau = 2 * math.pi;
int f(int a, int b) => a > b ? a : b;
''',
      'a > b ? a : b',
      'math.max(a, b)',
    );
  }

  /// For `a = double.nan` and `b = 1.0`, `a < b ? a : b` is `1.0`, but
  /// `min(a, b)` is `NaN`.
  Future<void> test_doubleOperandsAreKept() async {
    await assertNoDiagnostics(
      'double f(double a, double b) => a < b ? a : b;\n',
    );
  }

  /// For `a = 1.0` and `b = double.nan`, `a > b ? b : a` is `1.0`, but
  /// `min(a, b)` is `NaN`.
  Future<void> test_doubleOperandsOfAGreaterCheckAreKept() async {
    await assertNoDiagnostics(
      'double f(double a, double b) => a > b ? b : a;\n',
    );
  }

  /// For `a = 1` and `b = 1.0`, `a < b ? a : b` is `1.0`, but `min(a, b)` is
  /// `1`.
  Future<void> test_numOperandsAreKept() async {
    await assertNoDiagnostics('num f(num a, num b) => a < b ? a : b;\n');
  }

  Future<void> test_operandThatCallsAFunctionIsKept() async {
    await assertNoDiagnostics('''
int g() => 1;
int f(int b) => g() < b ? g() : b;
''');
  }

  Future<void> test_conditionalThatPicksAThirdValueIsKept() async {
    await assertNoDiagnostics('int f(int a, int b, int c) => a < b ? a : c;\n');
  }

  Future<void> test_equalityIsKept() async {
    await assertNoDiagnostics('int f(int a, int b) => a == b ? a : b;\n');
  }

  Future<void> test_constantIsKept() async {
    await assertNoDiagnostics('''
const a = 1;
const b = 2;
const c = a < b ? a : b;
''');
  }

  Future<void> test_defaultValueIsKept() async {
    await assertNoDiagnostics('''
const a = 1;
const b = 2;
int f([int c = a < b ? a : b]) => c;
''');
  }

  Future<void> test_localDeclarationOfTheSameNameIsKept() async {
    await assertNoDiagnostics('''
int f(int a, int b) {
  int min(int x, int y) => x + y;
  return min(a, b) + (a < b ? a : b);
}
''');
  }

  Future<void> test_memberOfTheSameNameIsKept() async {
    await assertNoDiagnostics('''
class C {
  int max = 0;
  int f(int a, int b) => a > b ? a : b;
}
''');
  }

  Future<void> test_topLevelDeclarationOfTheSameNameIsKept() async {
    await assertNoDiagnostics('''
int min(int x, int y) => x + y;
int f(int a, int b) => a < b ? a : b;
''');
  }

  Future<void> test_importThatHidesTheFunctionIsKept() async {
    await assertNoDiagnostics('''
import 'dart:math' show max;

int f(int a, int b) => max(a, b) + (a < b ? a : b);
''');
  }
}
