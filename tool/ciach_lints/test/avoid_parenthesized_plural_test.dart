/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names
// The tests name the text that the rule flags, which no user sees.
// ignore_for_file: ciach_lints/avoid_parenthesized_plural

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:ciach_lints/src/avoid_parenthesized_plural.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AvoidParenthesizedPluralTest);
  });
}

@reflectiveTest
class AvoidParenthesizedPluralTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = AvoidParenthesizedPlural();
    super.setUp();
  }

  /// Checks that each of [flagged] in [code] is flagged, in order.
  Future<void> assertFlags(String code, List<String> flagged) async {
    var from = 0;
    await assertDiagnostics(code, [
      for (final word in flagged)
        lint(
          from = code.indexOf(word, from),
          word.length,
          messageContainsAll: ["'$word'"],
        ),
    ]);
  }

  Future<void> test_wordAfterInterpolation_isFlagged() async {
    await assertFlags(
      r'''
String f(int n) => 'Found $n file(s).';
''',
      ['file(s)'],
    );
  }

  Future<void> test_wordAfterInterpolationWithEs_isFlagged() async {
    await assertFlags(
      r'''
String f(int n) => 'Found $n match(es).';
''',
      ['match(es)'],
    );
  }

  Future<void> test_wordAtTheStartOfTheString_isFlagged() async {
    await assertFlags(
      '''
const s = 'Line(s) removed';
''',
      ['Line(s)'],
    );
  }

  Future<void> test_wordAtTheEndOfTheString_isFlagged() async {
    await assertFlags(
      '''
const s = "removed line(s)";
''',
      ['line(s)'],
    );
  }

  Future<void> test_wordBeforeAComma_isFlagged() async {
    await assertFlags(
      '''
const s = 'key(s), value(s): none';
''',
      ['key(s)', 'value(s)'],
    );
  }

  Future<void> test_eachPartOfAdjacentStrings_isFlagged() async {
    await assertFlags(
      '''
const s = 'one file(s) '
    'and two class(s)';
''',
      ['file(s)', 'class(s)'],
    );
  }

  Future<void> test_wordInAComment_isKept() async {
    await assertNoDiagnostics('''
// Counts the file(s).
const s = 'files';
''');
  }

  Future<void> test_parenthesizedSOrEsAfterASpace_isKept() async {
    await assertNoDiagnostics('''
const s = 'one or more (s) or (es) markers';
''');
  }

  Future<void> test_callWithAnArgumentNamedSOrEs_isKept() async {
    await assertNoDiagnostics('''
const a = 'int.parse(s)';
const b = 'f(s)';
const c = 'print(s);';
const d = 'g(print(s))';
const e = 'call(s).length';
const f = 'int.parse(es)';
const g = 'print(es);';
''');
  }

  Future<void> test_rawString_isKept() async {
    await assertNoDiagnostics('''
const s = r'file(s)';
''');
  }

  Future<void> test_multilineString_isKept() async {
    await assertNoDiagnostics("""
const s = '''
file(s)
''';
""");
  }

  Future<void> test_interpolatedExpression_isKept() async {
    await assertNoDiagnostics(r'''
String f(String Function(String) g, String s) => 'a ${g(s)} b';
''');
  }
}
