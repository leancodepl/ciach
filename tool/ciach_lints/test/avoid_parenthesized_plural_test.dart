/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names
// The tests name the text that the rule flags, which no user sees.
// ignore_for_file: ciach_lints/avoid_parenthesized_plural

import 'package:analyzer/src/test_utilities/test_code_format.dart';
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:ciach_lints/src/avoid_parenthesized_plural.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/flags.dart';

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

  /// Checks that the words that are marked in [content] are flagged, each with
  /// a message that names it.
  Future<void> assertFlagsWords(String content) {
    final TestCode(:code, :ranges) = .parse(content);
    return assertDiagnosticsInRanges(
      content,
      messageContainsAll: [
        for (final TestCodeRange(:sourceRange) in ranges)
          ["'${code.substring(sourceRange.offset, sourceRange.end)}'"],
      ],
    );
  }

  Future<void> test_wordAfterInterpolation_isFlagged() async {
    await assertFlagsWords(r'''
String f(int n) => 'Found $n [!file(s)!].';
''');
  }

  Future<void> test_wordAfterInterpolationWithEs_isFlagged() async {
    await assertFlagsWords(r'''
String f(int n) => 'Found $n [!match(es)!].';
''');
  }

  Future<void> test_wordAtTheStartOfTheString_isFlagged() async {
    await assertFlagsWords('''
const s = '[!Line(s)!] removed';
''');
  }

  Future<void> test_wordAtTheEndOfTheString_isFlagged() async {
    await assertFlagsWords('''
const s = "removed [!line(s)!]";
''');
  }

  Future<void> test_wordBeforeAComma_isFlagged() async {
    await assertFlagsWords('''
const s = '/*[0*/key(s)/*0]*/, /*[1*/value(s)/*1]*/: none';
''');
  }

  Future<void> test_eachPartOfAdjacentStrings_isFlagged() async {
    await assertFlagsWords('''
const s = 'one /*[0*/file(s)/*0]*/ '
    'and two /*[1*/class(s)/*1]*/';
''');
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
