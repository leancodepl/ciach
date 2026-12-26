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

  Future<void> test_listOfBecomesAListLiteral() async {
    await assertReplaces(
      'List<int> f(Iterable<int> xs) => [!List.of(xs)!];\n',
      '[...xs]',
    );
  }

  Future<void> test_setOfBecomesASetLiteral() async {
    await assertReplaces(
      'Set<int> f(Iterable<int> xs) => [!Set.of(xs)!];\n',
      '{...xs}',
    );
  }

  Future<void> test_mapOfBecomesAMapLiteral() async {
    await assertReplaces(
      'Map<String, int> f(Map<String, int> xs) => [!Map.of(xs)!];\n',
      '{...xs}',
    );
  }

  Future<void> test_dotShorthandBecomesALiteral() async {
    await assertReplaces(
      'List<num> f(List<int> xs) => [!.of(xs)!];\n',
      '[...xs]',
    );
  }

  Future<void> test_typeArgumentOfAListIsKept() async {
    await assertReplaces(
      'final xs = [1];\nfinal copy = [!List<num>.of(xs)!];\n',
      '<num>[...xs]',
    );
  }

  Future<void> test_typeArgumentsOfAMapAreKept() async {
    await assertReplaces(
      'final xs = {1: 2};\nfinal copy = [!Map<num, Object>.of(xs)!];\n',
      '<num, Object>{...xs}',
    );
  }

  Future<void> test_prefixAndNewAreRemoved() async {
    await assertReplaces('''
import 'dart:core';
import 'dart:core' as core;

final copy = [!new core.List.of([1])!];
''', '[...[1]]');
  }

  Future<void> test_copyOfACopyIsReplacedInOneRun() async {
    await assertFixes(
      'List<int> f(Set<int> xs) => /*[0*/List.of(/*[1*/Set.of(xs)/*1]*/)/*0]*/;\n',
      fixed: 'List<int> f(Set<int> xs) => [...{...xs}];\n',
    );
  }

  Future<void> test_commentInTheSourceIsKept() async {
    await assertReplaces(
      'List<int> f(List<int> xs) => [!List.of(xs.where((x) => /* odd */ x.isOdd))!];\n',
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
    await assertReplaces('''
void f(List<int> xs) {
  [!Set<int>.of(xs)!].toList();
}
''', '<int>{...xs}');
  }

  Future<void> test_listAtTheStartOfAStatementIsReplaced() async {
    await assertReplaces('''
void f(List<int> xs) {
  [!List.of(xs)!].toList();
}
''', '[...xs]');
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
