/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:ciach_lints/src/avoid_search_loops.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/collection.dart';
import 'support/fixes.dart';
import 'support/flags.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AvoidSearchLoopsTest);
  });
}

@reflectiveTest
class AvoidSearchLoopsTest() extends FixTest {
  @override
  void setUp() {
    rule = AvoidSearchLoops();
    super.setUp();
    addCollectionPackage();
  }

  @override
  FixProducer get fix => ReplaceSearchLoop.new;

  /// Checks that the header of the `for` loop in [snippet], whose iterable
  /// has no parentheses, is flagged with [replacement] as the suggestion. The
  /// fix must replace the loop and the `return` after it, which end the
  /// function, and add [addedImport]. The snippet follows [predicates].
  Future<void> assertRewrites(
    String snippet,
    String replacement, {
    String addedImport = '',
  }) async {
    final code = '$predicates$snippet';
    final start = code.indexOf('for (');
    final end = code.indexOf(')', code.indexOf(' in ', start)) + 1;
    await assertFlags(
      code,
      code.substring(start, end),
      messageContainsAll: ["'$replacement'"],
    );
    final fixed = code.replaceRange(
      start,
      code.lastIndexOf('\n}'),
      replacement,
    );
    await assertFix(code, '$addedImport$fixed');
  }

  Future<void> assertKeeps(String snippet) =>
      assertNoDiagnostics('$predicates$snippet');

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
      'return xs.firstWhereOrNull((x) => x > 0);',
      addedImport: collectionImport,
    );
  }

  Future<void> test_loopWithoutBracesThatReturnsTrueBecomesAny() async {
    await assertRewrites('''
bool f(List<int> xs) {
  print(xs);
  for (final x in xs) if (odd(x)) return true;
  return false;
}
''', 'return xs.any(odd);');
  }

  Future<void> test_loopThatReturnsTrueOnANegationBecomesNegatedEvery() async {
    await assertRewrites('''
bool f(List<int> xs) {
  for (final x in xs) {
    if (!seen.contains(x)) return true;
  }
  return false;
}
''', 'return !xs.every(seen.contains);');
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
      'return xs.none((x) => x.isEven);',
      addedImport: collectionImport,
    );
  }

  Future<void> test_loopThatReturnsFalseOnANegationBecomesEvery() async {
    await assertRewrites('''
bool f(List<int> xs) {
  for (final x in xs) {
    if (!odd(x)) return false;
  }
  return true;
}
''', 'return xs.every(odd);');
  }

  Future<void> test_loopInAnAsyncFunctionIsFlagged() async {
    await assertRewrites('''
Future<bool> f(List<int> xs) async {
  await Future<void>.value();
  for (final x in xs) {
    if (x > 0) return true;
  }
  return false;
}
''', 'return xs.any((x) => x > 0);');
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
