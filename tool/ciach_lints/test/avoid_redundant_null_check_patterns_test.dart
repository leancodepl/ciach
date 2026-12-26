/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer/src/diagnostic/diagnostic.dart' as diag;
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:ciach_lints/src/avoid_redundant_null_check_patterns.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';
import 'support/flags.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AvoidRedundantNullCheckPatternsTest);
  });
}

@reflectiveTest
class AvoidRedundantNullCheckPatternsTest() extends FixTest {
  @override
  void setUp() {
    rule = AvoidRedundantNullCheckPatterns();
    super.setUp();
  }

  @override
  FixProducer get fix => RemoveNullCheckPattern.new;

  /// Checks that the null-check pattern that is marked in [content] is flagged
  /// with [kind] in the message and [replacement] in the correction, and that
  /// the fix replaces it.
  Future<void> assertReplacesPattern(
    String content, {
    required String kind,
    required String replacement,
  }) => assertFixes(
    content,
    messageContainsAll: [
      [kind],
    ],
    correctionContains: ["'$replacement'"],
    fixed: replaceRanges(content, replacement),
  );

  Future<void> test_recordPattern() async {
    await assertReplacesPattern(
      '''
void f((int, String)? pair) {
  if (pair case [!(final count, final name)?!]) print(name * count);
}
''',
      kind: 'a record pattern',
      replacement: '(final count, final name)',
    );
  }

  Future<void> test_recordPatternWithNamedFields() async {
    await assertReplacesPattern(
      '''
int f(({int start, int end})? range) => switch (range) {
  [!(:final start, :final end)?!] => end - start,
  null => 0,
};
''',
      kind: 'a record pattern',
      replacement: '(:final start, :final end)',
    );
  }

  Future<void> test_listPattern() async {
    await assertReplacesPattern(
      '''
void f(List<int>? numbers) {
  if (numbers case [![final first, ...]?!]) print(first + numbers.length);
}
''',
      kind: 'a list pattern',
      replacement: '[final first, ...]',
    );
  }

  Future<void> test_mapPattern() async {
    await assertReplacesPattern(
      '''
void f(Map<String, int>? counts) {
  if (counts case [!{'a': final a}?!]) print(a + 1);
}
''',
      kind: 'a map pattern',
      replacement: "{'a': final a}",
    );
  }

  Future<void> test_objectPatternOfGenericClass() async {
    await assertReplacesPattern(
      '''
class Box<T> {
  Box(this.value);
  final T value;
}

void f(Box<int>? box) {
  if (box case [!Box(:final value)?!]) print(value + 1);
}
''',
      kind: 'an object pattern of a non-nullable type',
      replacement: 'Box(:final value)',
    );
  }

  Future<void> test_patternInParentheses() async {
    await assertReplacesPattern(
      '''
void f(Object? o) {
  if (o case [!(int())?!]) print(o + 1);
}
''',
      kind: 'an object pattern of a non-nullable type',
      replacement: 'int()',
    );
  }

  Future<void> test_patternOnDynamicValue() async {
    await assertReplacesPattern(
      '''
void f(dynamic d) {
  if (d case [![final first]?!]) print(first);
}
''',
      kind: 'a list pattern',
      replacement: '[final first]',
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
