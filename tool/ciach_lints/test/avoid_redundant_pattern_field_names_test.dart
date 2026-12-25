/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:checks/checks.dart';
import 'package:ciach_lints/src/avoid_redundant_pattern_field_names.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AvoidRedundantPatternFieldNamesTest);
  });
}

/// Declarations that the snippets of the tests match on.
const _types = '''
class Point {
  Point(this.x, this.y);
  final int x;
  final int y;
}

class Token {
  Token(this.text);
  final String? text;
}
''';

@reflectiveTest
class AvoidRedundantPatternFieldNamesTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = AvoidRedundantPatternFieldNames();
    super.setUp();
  }

  /// Checks that [snippet], after [_types], gets one diagnostic on each
  /// field name in [flagged], whose correction suggests the matching
  /// [replacements], and that the fix turns it into [fixed], which compiles
  /// and leaves nothing for the lint to flag.
  Future<void> assertRemoves(
    String snippet,
    List<String> flagged, {
    required List<String> replacements,
    required String fixed,
  }) async {
    final code = '$_types\n$snippet';
    await assertDiagnostics(code, [
      for (final (i, name) in flagged.indexed)
        lint(
          code.indexOf(name),
          name.length,
          correctionContains: "'${replacements[i]}'",
        ),
    ]);
    check(
      await applyFixes(
        code,
        AvoidRedundantPatternFieldNames.code,
        RemovePatternFieldName.new,
      ),
    ).equals('$_types\n$fixed');
    final file = newFile('$testPackageLibPath/fixed.dart', '$_types\n$fixed');
    check((await resolveFile(file.path)).diagnostics).isEmpty;
  }

  Future<void> assertKeeps(String snippet) =>
      assertNoDiagnostics('$_types\n$snippet');

  Future<void> test_fieldOfPatternAssignment() async {
    await assertRemoves(
      '''
void f(({int a, int b}) r) {
  int a, b;
  (a: a, :b) = r;
  print(a + b);
}
''',
      ['a:'],
      replacements: [':a'],
      fixed: '''
void f(({int a, int b}) r) {
  int a, b;
  (:a, :b) = r;
  print(a + b);
}
''',
    );
  }

  Future<void> test_nullCheckedField() async {
    await assertRemoves(
      '''
void f(Token t) {
  if (t case Token(text: final text?)) print(text.length);
}
''',
      ['text:'],
      replacements: [':final text?'],
      fixed: '''
void f(Token t) {
  if (t case Token(:final text?)) print(text.length);
}
''',
    );
  }

  Future<void> test_nullAssertedField() async {
    await assertRemoves(
      '''
void f(Token t) {
  final Token(text: text!) = t;
  print(text.length);
}
''',
      ['text:'],
      replacements: [':text!'],
      fixed: '''
void f(Token t) {
  final Token(:text!) = t;
  print(text.length);
}
''',
    );
  }

  Future<void> test_castField() async {
    await assertRemoves(
      '''
void f((Object, {Object y}) r) {
  final (_, y: y as int) = r;
  print(y + 1);
}
''',
      ['y:'],
      replacements: [':y as int'],
      fixed: '''
void f((Object, {Object y}) r) {
  final (_, :y as int) = r;
  print(y + 1);
}
''',
    );
  }

  Future<void> test_commentBeforeThePatternStays() async {
    await assertRemoves(
      '''
void f(Token t) {
  if (t case Token(text: /* nullable */ final text?)) print(text.length);
}
''',
      ['text:'],
      replacements: [':final text?'],
      fixed: '''
void f(Token t) {
  if (t case Token(: /* nullable */ final text?)) print(text.length);
}
''',
    );
  }

  Future<void> test_nullCheckedFieldInParenthesesOfRecordPattern() async {
    await assertRemoves(
      '''
void f(({String? name}) r) {
  if (r case (name: (final name?))) print(name.length);
}
''',
      ['name:'],
      replacements: [':(final name?)'],
      fixed: '''
void f(({String? name}) r) {
  if (r case (:(final name?))) print(name.length);
}
''',
    );
  }

  Future<void>
  test_fieldThatOnlyDeclaresTheVariableIsLeftToSimplifyVariablePattern() async {
    await assertKeeps('''
int f(Point p) => switch (p) {
  Point(x: final x, y: final int y) => x + y,
};
''');
  }

  Future<void>
  test_fieldThatOnlyDeclaresTheVariableInParenthesesIsLeftToSimplifyVariablePattern() async {
    await assertKeeps('''
int f(Point p) => switch (p) {
  Point(x: (final x), y: ((final y))) => x + y,
};
''');
  }

  Future<void> test_variableOfAnotherNameIsKept() async {
    await assertKeeps('''
void f(Token t) {
  if (t case Token(text: final value?)) print(value.length);
}
''');
  }

  Future<void> test_variableWithAnotherTestIsKept() async {
    await assertKeeps('''
void f(Token t) {
  if (t case Token(text: final text? && != 'a')) print(text.length);
}
''');
  }

  Future<void> test_variableInsideAnotherPatternIsKept() async {
    await assertKeeps('''
void f(({(int, int)? x}) r) {
  if (r case (x: (final x, _)?)) print(x);
}
''');
  }

  Future<void> test_positionalFieldIsKept() async {
    await assertKeeps('''
void f((int, int) r) {
  final (x, y) = r;
  print(x + y);
}
''');
  }
}
