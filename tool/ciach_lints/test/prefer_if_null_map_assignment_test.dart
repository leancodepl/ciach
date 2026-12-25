/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:checks/checks.dart';
import 'package:ciach_lints/src/prefer_if_null_map_assignment.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferIfNullMapAssignmentTest);
  });
}

@reflectiveTest
class PreferIfNullMapAssignmentTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = PreferIfNullMapAssignment();
    super.setUp();
  }

  /// Checks that [flagged] in [code] is flagged with [replacement] as the
  /// suggestion, and that the fix replaces it. The fixed code must compile
  /// with no diagnostics.
  Future<void> assertReplaces(
    String code,
    String flagged,
    String replacement,
  ) async {
    await assertDiagnostics(code, [
      lint(
        code.indexOf(flagged),
        flagged.length,
        messageContainsAll: ["'$replacement'"],
      ),
    ]);
    final fixed = code.replaceFirst(flagged, replacement);
    check(
      await applyFixes(
        code,
        PreferIfNullMapAssignment.code,
        ReplaceWithIfNullAssignment.new,
      ),
    ).equals(fixed);
    final file = newFile('$testPackageLibPath/fixed.dart', fixed);
    check((await resolveFile(file.path)).diagnostics).isEmpty;
  }

  Future<void> test_assignmentInBracesBecomesIfNullAssignment() async {
    await assertReplaces(
      '''
void f(Map<String, int> counts, String key) {
  if (!counts.containsKey(key)) {
    counts[key] = 0;
  }
}
''',
      '''
if (!counts.containsKey(key)) {
    counts[key] = 0;
  }''',
      'counts[key] ??= 0;',
    );
  }

  Future<void> test_assignmentWithoutBracesBecomesIfNullAssignment() async {
    await assertReplaces(
      '''
void f(Map<String, List<int>> groups, String key) {
  if (!groups.containsKey(key)) groups[key] = [];
}
''',
      'if (!groups.containsKey(key)) groups[key] = [];',
      'groups[key] ??= [];',
    );
  }

  Future<void> test_fieldOfThisAndLiteralKeyAreFlagged() async {
    await assertReplaces(
      '''
class C {
  final cache = <int, String>{};

  void f(String Function() compute) {
    if (!this.cache.containsKey(1)) this.cache[1] = compute();
  }
}
''',
      'if (!this.cache.containsKey(1)) this.cache[1] = compute();',
      'this.cache[1] ??= compute();',
    );
  }

  Future<void> test_doubleKeyIsFlagged() async {
    await assertReplaces(
      '''
void f(Map<double, int> counts) {
  if (!counts.containsKey(1.5)) counts[1.5] = 0;
}
''',
      'if (!counts.containsKey(1.5)) counts[1.5] = 0;',
      'counts[1.5] ??= 0;',
    );
  }

  Future<void> test_nullKeyIsFlagged() async {
    await assertReplaces(
      '''
void f(Map<int?, int> counts) {
  if (!counts.containsKey(null)) counts[null] = 0;
}
''',
      'if (!counts.containsKey(null)) counts[null] = 0;',
      'counts[null] ??= 0;',
    );
  }

  Future<void> test_constCollectionKeyIsFlagged() async {
    await assertReplaces(
      '''
void f(Map<List<int>, int> counts) {
  if (!counts.containsKey(const [1])) counts[const [1]] = 0;
}
''',
      'if (!counts.containsKey(const [1])) counts[const [1]] = 0;',
      'counts[const [1]] ??= 0;',
    );
  }

  Future<void> test_recordOfConstantsKeyIsFlagged() async {
    await assertReplaces(
      '''
void f(Map<(int, String), int> counts) {
  if (!counts.containsKey((1, "a"))) counts[(1, "a")] = 0;
}
''',
      'if (!counts.containsKey((1, "a"))) counts[(1, "a")] = 0;',
      'counts[(1, "a")] ??= 0;',
    );
  }

  Future<void> test_constConstructorCallKeyIsFlagged() async {
    await assertReplaces(
      '''
class Point {
  const Point();
}

void f(Map<Point, int> counts) {
  if (!counts.containsKey(const Point())) counts[const Point()] = 0;
}
''',
      'if (!counts.containsKey(const Point())) counts[const Point()] = 0;',
      'counts[const Point()] ??= 0;',
    );
  }

  Future<void> test_constantExpressionKeyIsFlagged() async {
    await assertReplaces(
      '''
const limit = 1;

void f(Map<int, int> counts) {
  if (!counts.containsKey(limit + 1)) counts[limit + 1] = 0;
}
''',
      'if (!counts.containsKey(limit + 1)) counts[limit + 1] = 0;',
      'counts[limit + 1] ??= 0;',
    );
  }

  Future<void> test_collectionKeyThatIsNotConstIsKept() async {
    await assertNoDiagnostics('''
void f(Map<List<int>, int> counts) {
  if (!counts.containsKey([1])) counts[[1]] = 0;
}
''');
  }

  Future<void> test_constructorCallKeyThatIsNotConstIsKept() async {
    await assertNoDiagnostics('''
class Point {
  const Point();
}

void f(Map<Point, int> counts) {
  if (!counts.containsKey(Point())) counts[Point()] = 0;
}
''');
  }

  Future<void> test_recordKeyWithACollectionThatIsNotConstIsKept() async {
    await assertNoDiagnostics('''
void f(Map<(int, List<int>), int> counts) {
  if (!counts.containsKey((1, [2]))) counts[(1, [2])] = 0;
}
''');
  }

  Future<void> test_conditionalKeyWithACollectionThatIsNotConstIsKept() async {
    await assertNoDiagnostics('''
const limit = 1;

void f(Map<List<int>, int> counts) {
  if (!counts.containsKey(limit == 1 ? [1] : const [2])) counts[limit == 1 ? [1] : const [2]] = 0;
}
''');
  }

  Future<void> test_nullableValueTypeIsKept() async {
    await assertNoDiagnostics('''
void f(Map<String, int?> counts, String key) {
  if (!counts.containsKey(key)) counts[key] = 0;
}
''');
  }

  Future<void> test_valueTypeParameterIsKept() async {
    await assertNoDiagnostics('''
void f<V>(Map<String, V> values, String key, V value) {
  if (!values.containsKey(key)) values[key] = value;
}
''');
  }

  Future<void> test_ifWithAnElseIsKept() async {
    await assertNoDiagnostics('''
void f(Map<String, int> counts, String key) {
  if (!counts.containsKey(key)) {
    counts[key] = 0;
  } else {
    counts[key] = 1;
  }
}
''');
  }

  Future<void> test_ifWithMoreStatementsIsKept() async {
    await assertNoDiagnostics('''
void f(Map<String, int> counts, String key) {
  if (!counts.containsKey(key)) {
    print(key);
    counts[key] = 0;
  }
}
''');
  }

  Future<void> test_checkWithoutNegationIsKept() async {
    await assertNoDiagnostics('''
void f(Map<String, int> counts, String key) {
  if (counts.containsKey(key)) counts[key] = 0;
}
''');
  }

  Future<void> test_assignmentToAnotherKeyIsKept() async {
    await assertNoDiagnostics('''
void f(Map<String, int> counts, String key) {
  if (!counts.containsKey(key)) counts['other'] = 0;
}
''');
  }

  Future<void> test_assignmentToAnotherMapIsKept() async {
    await assertNoDiagnostics('''
void f(Map<String, int> counts, Map<String, int> other, String key) {
  if (!counts.containsKey(key)) other[key] = 0;
}
''');
  }

  Future<void> test_compoundAssignmentIsKept() async {
    await assertNoDiagnostics('''
void f(Map<String, int> counts, String key) {
  if (!counts.containsKey(key)) counts[key] ??= 0;
}
''');
  }

  Future<void> test_keyThatCallsAFunctionIsKept() async {
    await assertNoDiagnostics('''
String key() => 'a';
void f(Map<String, int> counts) {
  if (!counts.containsKey(key())) counts[key()] = 0;
}
''');
  }

  Future<void> test_mapThatCallsAFunctionIsKept() async {
    await assertNoDiagnostics('''
Map<String, int> counts() => {};
void f(String key) {
  if (!counts().containsKey(key)) counts()[key] = 0;
}
''');
  }

  Future<void> test_ifWithACommentIsKept() async {
    await assertNoDiagnostics('''
void f(Map<String, int> counts, String key) {
  if (!counts.containsKey(key)) {
    // Start counting.
    counts[key] = 0;
  }
}
''');
  }
}
