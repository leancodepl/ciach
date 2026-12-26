/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:ciach_lints/src/prefer_spread_copy.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';
import 'support/flags.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferSpreadCopyTest);
  });
}

@reflectiveTest
class PreferSpreadCopyTest() extends FixTest {
  @override
  void setUp() {
    rule = PreferSpreadCopy();
    super.setUp();
  }

  @override
  FixProducer get fix => ReplaceWithSpread.new;

  /// Checks that the call that is marked in [content] is flagged with
  /// [constructor] in the message and [replacement] in the correction, and
  /// that the fix replaces it.
  Future<void> assertBecomes(
    String content,
    String constructor,
    String replacement,
  ) => assertFixes(
    content,
    messageContainsAll: [
      ["'$constructor'"],
    ],
    correctionContains: ["'$replacement'"],
    fixed: replaceRanges(content, replacement),
  );

  Future<void> test_listOfBecomesAListLiteral() async {
    await assertBecomes(
      'List<int> f(Iterable<int> xs) => [!List.of(xs)!];\n',
      'List.of',
      '[...xs]',
    );
  }

  Future<void> test_setOfBecomesASetLiteral() async {
    await assertBecomes(
      'Set<int> f(Iterable<int> xs) => [!Set.of(xs)!];\n',
      'Set.of',
      '{...xs}',
    );
  }

  Future<void> test_mapOfBecomesAMapLiteral() async {
    await assertBecomes(
      'Map<String, int> f(Map<String, int> xs) => [!Map.of(xs)!];\n',
      'Map.of',
      '{...xs}',
    );
  }

  Future<void> test_dotShorthandBecomesALiteral() async {
    await assertBecomes(
      'List<num> f(List<int> xs) => [!.of(xs)!];\n',
      'List.of',
      '[...xs]',
    );
  }

  Future<void> test_typeArgumentOfAListIsKept() async {
    await assertBecomes(
      'final xs = [1];\nfinal copy = [!List<num>.of(xs)!];\n',
      'List.of',
      '<num>[...xs]',
    );
  }

  Future<void> test_typeArgumentsOfAMapAreKept() async {
    await assertBecomes(
      'final xs = {1: 2};\nfinal copy = [!Map<num, Object>.of(xs)!];\n',
      'Map.of',
      '<num, Object>{...xs}',
    );
  }

  Future<void> test_prefixAndNewAreRemoved() async {
    await assertBecomes(
      '''
import 'dart:core';
import 'dart:core' as core;

final copy = [!new core.List.of([1])!];
''',
      'List.of',
      '[...[1]]',
    );
  }

  Future<void> test_copyOfACopyIsReplacedInOneRun() async {
    await assertFixes(
      'List<int> f(Set<int> xs) => /*[0*/List.of(/*[1*/Set.of(xs)/*1]*/)/*0]*/;\n',
      fixed: 'List<int> f(Set<int> xs) => [...{...xs}];\n',
    );
  }

  Future<void> test_commentInTheSourceIsKept() async {
    await assertBecomes(
      'List<int> f(List<int> xs) => [!List.of(xs.where((x) => /* odd */ x.isOdd))!];\n',
      'List.of',
      '[...xs.where((x) => /* odd */ x.isOdd)]',
    );
  }

  Future<void> test_commentNextToTheSourceIsNotFlagged() async {
    await assertNoDiagnostics('''
List<int> before(List<int> xs) => List.of(/* all */ xs);
List<int> after(List<int> xs) => List.of(xs /* all */);
''');
  }

  Future<void> test_growableIsNotFlagged() async {
    await assertNoDiagnostics(
      'List<int> f(List<int> xs) => List.of(xs, growable: false);\n',
    );
  }

  Future<void> test_typedefIsNotFlagged() async {
    await assertNoDiagnostics('''
typedef Nums = List<num>;
final copy = Nums.of([1]);
''');
  }

  Future<void> test_dynamicSourceIsNotFlagged() async {
    await assertNoDiagnostics('Set<int> f(dynamic xs) => Set.of(xs);\n');
  }

  Future<void> test_braceThatWouldStartAStatementIsNotFlagged() async {
    await assertNoDiagnostics('''
void f(List<int> xs) {
  Set.of(xs).toList();
}
''');
  }

  Future<void> test_typedSetAtTheStartOfAStatementIsReplaced() async {
    await assertBecomes(
      '''
void f(List<int> xs) {
  [!Set<int>.of(xs)!].toList();
}
''',
      'Set.of',
      '<int>{...xs}',
    );
  }

  Future<void> test_listAtTheStartOfAStatementIsReplaced() async {
    await assertBecomes(
      '''
void f(List<int> xs) {
  [!List.of(xs)!].toList();
}
''',
      'List.of',
      '[...xs]',
    );
  }

  Future<void> test_otherConstructorsAreNotFlagged() async {
    await assertNoDiagnostics('''
class Set2<T> {
  Set2.of(Iterable<T> xs);
}

final a = List<int>.from([1]);
final b = Set2.of([1]);
final c = List<int>.of;
''');
  }

  Future<void> test_otherClassNamedListIsNotFlagged() async {
    await assertNoDiagnostics('''
class List<T> {
  List.of(Iterable<T> xs);
}

final copy = List.of({1});
''');
  }
}
