/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:ciach_lints/src/avoid_search_loops.dart';
import 'package:test/test.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AvoidSearchLoopsTest);
  });
}

const _import = "import 'package:collection/collection.dart';\n\n";

/// Declarations that the snippets of the tests use. The analyzer's mock SDK
/// has no `Iterable.any` or `Iterable.every`, so an extension stands in for
/// them.
const _helpers = '''
bool odd(int x) => x.isOdd;
final seen = <int>{};

extension AnyAndEvery<T> on Iterable<T> {
  bool any(bool Function(T element) test) => where(test).isNotEmpty;
  bool every(bool Function(T element) test) =>
      where(test).length == length;
}
''';

@reflectiveTest
class AvoidSearchLoopsTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = AvoidSearchLoops();
    super.setUp();
    newPackage('collection').addFile('lib/collection.dart', '''
extension IterableExtension<T> on Iterable<T> {
  bool none(bool Function(T element) test) => where(test).isEmpty;
  T? firstWhereOrNull(bool Function(T element) test) =>
      where(test).isEmpty ? null : where(test).first;
}
''');
    writeTestPackageConfig2();
  }

  /// Checks that the header of the first `for` loop in [snippet], whose
  /// iterable has no parentheses, is flagged with [replacement] as the
  /// suggestion, and that the fix turns [snippet] into [fixed], adding the
  /// `package:collection` import when [addsImport]. Both get [_helpers]
  /// first. The fixed code must compile with no diagnostics.
  Future<void> assertRewrites(
    String snippet, {
    required String replacement,
    required String fixed,
    bool addsImport = false,
  }) async {
    final code = '$_helpers$snippet';
    final start = code.indexOf('for (');
    final end = code.indexOf(')', code.indexOf(' in ', start)) + 1;
    await assertDiagnostics(code, [
      lint(start, end - start, messageContainsAll: ["'$replacement'"]),
    ]);
    final fixedCode = '${addsImport ? _import : ''}$_helpers$fixed';
    expect(
      await applyFixes(code, AvoidSearchLoops.code, ReplaceSearchLoop.new),
      fixedCode,
    );
    final file = newFile('$testPackageLibPath/fixed.dart', fixedCode);
    expect((await resolveFile(file.path)).diagnostics, isEmpty);
  }

  Future<void> assertKeeps(String snippet) =>
      assertNoDiagnostics('$_helpers$snippet');

  Future<void> test_loopThatReturnsTheElementBecomesFirstWhereOrNull() async {
    await assertRewrites(
      '''
int? f(List<int> xs) {
  for (final x in xs) {
    if (x > 0) {
      return x;
    }
  }
  return null;
}
''',
      replacement: 'return xs.firstWhereOrNull((x) => x > 0);',
      fixed: '''
int? f(List<int> xs) {
  return xs.firstWhereOrNull((x) => x > 0);
}
''',
      addsImport: true,
    );
  }

  Future<void> test_loopWithoutBracesThatReturnsTrueBecomesAny() async {
    await assertRewrites(
      '''
bool f(List<int> xs) {
  print(xs);
  for (final x in xs) if (odd(x)) return true;
  return false;
}
''',
      replacement: 'return xs.any(odd);',
      fixed: '''
bool f(List<int> xs) {
  print(xs);
  return xs.any(odd);
}
''',
    );
  }

  Future<void> test_loopThatReturnsTrueOnANegationBecomesNegatedEvery() async {
    await assertRewrites(
      '''
bool f(List<int> xs) {
  for (final x in xs) {
    if (!seen.contains(x)) return true;
  }
  return false;
}
''',
      replacement: 'return !xs.every(seen.contains);',
      fixed: '''
bool f(List<int> xs) {
  return !xs.every(seen.contains);
}
''',
    );
  }

  Future<void> test_loopThatReturnsFalseBecomesNone() async {
    await assertRewrites(
      '''
bool f(List<int> xs) {
  for (final x in xs) {
    if (x.isEven) return false;
  }
  return true;
}
''',
      replacement: 'return xs.none((x) => x.isEven);',
      fixed: '''
bool f(List<int> xs) {
  return xs.none((x) => x.isEven);
}
''',
      addsImport: true,
    );
  }

  Future<void> test_loopThatReturnsFalseOnANegationBecomesEvery() async {
    await assertRewrites(
      '''
bool f(List<int> xs) {
  for (final x in xs) {
    if (!odd(x)) return false;
  }
  return true;
}
''',
      replacement: 'return xs.every(odd);',
      fixed: '''
bool f(List<int> xs) {
  return xs.every(odd);
}
''',
    );
  }

  Future<void> test_loopInAnAsyncFunctionIsFlagged() async {
    await assertRewrites(
      '''
Future<bool> f(List<int> xs) async {
  await Future<void>.value();
  for (final x in xs) {
    if (x > 0) return true;
  }
  return false;
}
''',
      replacement: 'return xs.any((x) => x > 0);',
      fixed: '''
Future<bool> f(List<int> xs) async {
  await Future<void>.value();
  return xs.any((x) => x > 0);
}
''',
    );
  }

  Future<void> test_loopThatReturnsAnotherValueIsKept() async {
    await assertKeeps('''
int? f(List<int> xs) {
  for (final x in xs) {
    if (x > 0) return x + 1;
  }
  return null;
}
''');
  }

  Future<void> test_loopWithMoreStatementsIsKept() async {
    await assertKeeps('''
bool f(List<int> xs) {
  for (final x in xs) {
    print(x);
    if (x > 0) return true;
  }
  return false;
}
''');
  }

  Future<void> test_ifWithAnElseIsKept() async {
    await assertKeeps('''
bool f(List<int> xs) {
  for (final x in xs) {
    if (x > 0) {
      return true;
    } else {
      print(x);
    }
  }
  return false;
}
''');
  }

  Future<void> test_loopBeforeAnotherStatementIsKept() async {
    await assertKeeps('''
bool f(List<int> xs) {
  for (final x in xs) {
    if (x > 0) return true;
  }
  print(xs);
  return false;
}
''');
  }

  Future<void> test_sameReturnValuesAreKept() async {
    await assertKeeps('''
bool f(List<int> xs) {
  for (final x in xs) {
    if (x > 0) return true;
  }
  return true;
}
''');
  }

  Future<void> test_awaitForIsKept() async {
    await assertKeeps('''
Future<bool> f(Stream<int> xs) async {
  await for (final x in xs) {
    if (x > 0) return true;
  }
  return false;
}
''');
  }

  Future<void> test_conditionWithAnAwaitIsKept() async {
    await assertKeeps('''
Future<bool> check(int x) async => x > 0;
Future<bool> f(List<int> xs) async {
  for (final x in xs) {
    if (await check(x)) return true;
  }
  return false;
}
''');
  }

  Future<void> test_indexLoopIsKept() async {
    await assertKeeps('''
bool f(List<int> xs) {
  for (var i = 0; i < 3; i++) {
    if (xs.contains(i)) return true;
  }
  return false;
}
''');
  }

  Future<void> test_loopWithACommentIsKept() async {
    await assertKeeps('''
bool f(List<int> xs) {
  for (final x in xs) {
    // A positive element is enough.
    if (x > 0) return true;
  }
  return false;
}
''');
  }
}
