/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:ciach_lints/src/avoid_raw_css_with_typed_parameter.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/flags.dart';
import 'support/jaspr.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AvoidRawCssWithTypedParameterTest);
  });
}

@reflectiveTest
class AvoidRawCssWithTypedParameterTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = AvoidRawCssWithTypedParameter();
    super.setUp();
    addJasprPackage();
  }

  /// Checks that the key of [property] in [snippet], after the
  /// `package:jaspr` import, is flagged with [parameter] as the typed
  /// parameter.
  Future<void> assertFlagsProperty(
    String snippet,
    String property, {
    String? parameter,
  }) => assertFlags(
    '$jasprImport$snippet',
    "'$property'",
    messageContainsAll: ["'${parameter ?? property}'"],
  );

  Future<void> assertKeeps(String snippet) =>
      assertNoDiagnostics('$jasprImport$snippet');

  Future<void> test_unitPropertyWithAnyValue_isFlagged() async {
    await assertFlagsProperty(
      "const s = Styles(raw: {'width': 'calc(100% - 2rem)'});\n",
      'width',
    );
  }

  Future<void> test_longhandOfATypedShorthand_isFlagged() async {
    await assertFlagsProperty(
      "const s = Styles(raw: {'padding-top': '1rem'});\n",
      'padding-top',
      parameter: 'padding',
    );
  }

  Future<void> test_keywordOfAnEnum_isFlagged() async {
    await assertFlagsProperty(
      "const s = Styles(raw: {'display': 'flex'});\n",
      'display',
    );
  }

  Future<void> test_keywordOfAStaticConstant_isFlagged() async {
    await assertFlagsProperty(
      "const s = Styles(raw: {'transition': 'inherit'});\n",
      'transition',
    );
  }

  Future<void> test_number_isFlagged() async {
    await assertFlagsProperty(
      "const s = Styles(raw: {'opacity': '0.5'});\n",
      'opacity',
    );
  }

  Future<void> test_numberOrKeyword_isFlagged() async {
    await assertFlagsProperty(
      "const s = Styles(raw: {'flex': '1'});\n",
      'flex',
    );
  }

  Future<void> test_dotShorthandConstructor_isFlagged() async {
    await assertFlagsProperty(
      "const Styles s = .new(raw: {'display': 'none'});\n",
      'display',
    );
  }

  Future<void> test_stylesMethod_isFlagged() async {
    await assertFlagsProperty(
      "final s = const Styles().styles(raw: {'display': 'flex'});\n",
      'display',
    );
  }

  Future<void> test_propertyThatTheCallHasNoParameterFor_isKept() async {
    await assertKeeps(
      "final s = const Styles().styles(raw: {'width': '1px'});\n",
    );
  }

  Future<void> test_customProperty_isKept() async {
    await assertKeeps("const s = Styles(raw: {'--width': '1px'});\n");
  }

  Future<void> test_propertyWithoutATypedParameter_isKept() async {
    await assertKeeps("const s = Styles(raw: {'text-wrap': 'balance'});\n");
  }

  Future<void> test_valueThatNoConstantHolds_isKept() async {
    await assertKeeps('''
const s = Styles(
  raw: {
    'display': 'contents',
    'transition': 'opacity 0.3s ease, content-visibility 0.3s allow-discrete',
    'flex': '1 1 0',
  },
);
''');
  }

  Future<void> test_importantValue_isKept() async {
    await assertKeeps("const s = Styles(raw: {'width': '1px !important'});\n");
  }

  Future<void> test_rawMapOfAnUnrelatedStyles_isKept() async {
    await assertNoDiagnostics('''
class Styles {
  const Styles({String? display, Map<String, String>? raw});
}

const s = Styles(raw: {'display': 'flex'});
''');
  }
}
