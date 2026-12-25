/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer/src/diagnostic/diagnostic.dart' as diag;
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:checks/checks.dart';
import 'package:ciach_lints/src/avoid_redundant_null_check_patterns.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AvoidRedundantNullCheckPatternsTest);
  });
}

@reflectiveTest
class AvoidRedundantNullCheckPatternsTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = AvoidRedundantNullCheckPatterns();
    super.setUp();
  }

  /// Checks that the null-check pattern [flagged] in [code] is flagged with
  /// [kind] in the message and [replacement] in the correction, and that
  /// the fix turns [code] into [fixed], which compiles and leaves nothing
  /// for the lint to flag.
  Future<void> assertRemoves(
    String code,
    String flagged, {
    required String kind,
    required String replacement,
    required String fixed,
  }) async {
    await assertDiagnostics(code, [
      lint(
        code.indexOf(flagged),
        flagged.length,
        messageContainsAll: [kind],
        correctionContains: "'$replacement'",
      ),
    ]);
    check(
      await applyFixes(
        code,
        AvoidRedundantNullCheckPatterns.code,
        RemoveNullCheckPattern.new,
      ),
    ).equals(fixed);
    final file = newFile('$testPackageLibPath/fixed.dart', fixed);
    check((await resolveFile(file.path)).diagnostics).isEmpty;
  }

  Future<void> test_recordPattern() async {
    await assertRemoves(
      '''
void f((int, String)? pair) {
  if (pair case (final count, final name)?) print(name * count);
}
''',
      '(final count, final name)?',
      kind: 'a record pattern',
      replacement: '(final count, final name)',
      fixed: '''
void f((int, String)? pair) {
  if (pair case (final count, final name)) print(name * count);
}
''',
    );
  }

  Future<void> test_recordPatternWithNamedFields() async {
    await assertRemoves(
      '''
int f(({int start, int end})? range) => switch (range) {
  (:final start, :final end)? => end - start,
  null => 0,
};
''',
      '(:final start, :final end)?',
      kind: 'a record pattern',
      replacement: '(:final start, :final end)',
      fixed: '''
int f(({int start, int end})? range) => switch (range) {
  (:final start, :final end) => end - start,
  null => 0,
};
''',
    );
  }

  Future<void> test_listPattern() async {
    await assertRemoves(
      '''
void f(List<int>? numbers) {
  if (numbers case [final first, ...]?) print(first + numbers.length);
}
''',
      '[final first, ...]?',
      kind: 'a list pattern',
      replacement: '[final first, ...]',
      fixed: '''
void f(List<int>? numbers) {
  if (numbers case [final first, ...]) print(first + numbers.length);
}
''',
    );
  }

  Future<void> test_mapPattern() async {
    await assertRemoves(
      '''
void f(Map<String, int>? counts) {
  if (counts case {'a': final a}?) print(a + 1);
}
''',
      "{'a': final a}?",
      kind: 'a map pattern',
      replacement: "{'a': final a}",
      fixed: '''
void f(Map<String, int>? counts) {
  if (counts case {'a': final a}) print(a + 1);
}
''',
    );
  }

  Future<void> test_objectPatternOfGenericClass() async {
    await assertRemoves(
      '''
class Box<T> {
  Box(this.value);
  final T value;
}

void f(Box<int>? box) {
  if (box case Box(:final value)?) print(value + 1);
}
''',
      'Box(:final value)?',
      kind: 'an object pattern of a non-nullable type',
      replacement: 'Box(:final value)',
      fixed: '''
class Box<T> {
  Box(this.value);
  final T value;
}

void f(Box<int>? box) {
  if (box case Box(:final value)) print(value + 1);
}
''',
    );
  }

  Future<void> test_patternInParentheses() async {
    await assertRemoves(
      '''
void f(Object? o) {
  if (o case (int())?) print(o + 1);
}
''',
      '(int())?',
      kind: 'an object pattern of a non-nullable type',
      replacement: 'int()',
      fixed: '''
void f(Object? o) {
  if (o case int()) print(o + 1);
}
''',
    );
  }

  Future<void> test_patternOnDynamicValue() async {
    await assertRemoves(
      '''
void f(dynamic d) {
  if (d case [final first]?) print(first);
}
''',
      '[final first]?',
      kind: 'a list pattern',
      replacement: '[final first]',
      fixed: '''
void f(dynamic d) {
  if (d case [final first]) print(first);
}
''',
    );
  }

  Future<void> test_objectPatternOfNullableTypeIsKept() async {
    await assertNoDiagnostics('''
typedef MaybeInt = int?;

void f(Object? o) {
  if (o case (MaybeInt())?) print(o);
}
''');
  }

  Future<void> test_objectPatternOfTypeParameterIsKept() async {
    await assertNoDiagnostics('''
void f<T>(Object? o) {
  if (o case (T())?) print(o);
}
''');
  }

  Future<void> test_variablePatternIsKept() async {
    await assertNoDiagnostics('''
void f(int? n) {
  if (n case final count?) print(count);
}
''');
  }

  Future<void> test_valueOfNonNullableTypeIsLeftToTheAnalyzer() async {
    await assertDiagnostics(
      '''
void f((int, int) pair) {
  if (pair case (final a, final b)?) print(a + b);
}
''',
      [error(diag.unnecessaryNullCheckPattern, 60, 1)],
    );
  }
}
