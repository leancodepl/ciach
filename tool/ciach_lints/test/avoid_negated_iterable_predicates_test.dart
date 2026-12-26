/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:ciach_lints/src/avoid_negated_iterable_predicates.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/collection.dart';
import 'support/fixes.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AvoidNegatedIterablePredicatesTest);
  });
}

/// The `package:collection` import and a use of it, so that the import is used
/// before and after the fix.
const _usedImport = '${collectionImport}final noneSeen = seen.none(odd);\n';

@reflectiveTest
class AvoidNegatedIterablePredicatesTest() extends FixTest {
  @override
  void setUp() {
    rule = AvoidNegatedIterablePredicates();
    super.setUp();
    addCollectionPackage();
  }

  @override
  FixProducer get fix => RemoveNegation.new;

  /// Checks that [flagged], returned by a function with [signature], is
  /// replaced with [replacement] by the rule and its fix, which adds the
  /// `package:collection` import when [replacement] needs it. The function
  /// follows [predicates] and, when [imported], [_usedImport].
  Future<void> assertBecomes(
    String signature,
    String flagged,
    String replacement, {
    bool imported = false,
  }) async {
    final needsImport =
        replacement.contains('none(') || replacement.contains('whereNot(');
    await assertReplaces(
      '${imported ? _usedImport : ''}$predicates$signature => $flagged;\n',
      flagged,
      replacement,
      addedImport: needsImport && !imported ? collectionImport : '',
    );
  }

  Future<void> assertKeeps(String snippet) =>
      assertNoDiagnostics('$predicates$snippet');

  Future<void> test_negatedAny() async {
    await assertBecomes(
      'bool f(List<int> xs)',
      '!xs.any((x) => x > 0)',
      'xs.none((x) => x > 0)',
    );
  }

  Future<void> test_negatedAnyWithImport() async {
    await assertBecomes(
      'bool f(List<int> xs)',
      '!xs.any(odd)',
      'xs.none(odd)',
      imported: true,
    );
  }

  Future<void> test_negatedNone() async {
    await assertBecomes(
      'bool f(List<int> xs)',
      '!xs.none(odd)',
      'xs.any(odd)',
      imported: true,
    );
  }

  Future<void> test_negatedAnyInParentheses() async {
    await assertBecomes(
      'bool f(List<int> xs)',
      '!(xs.any(odd))',
      'xs.none(odd)',
    );
  }

  Future<void> test_whereWithNegatedTearOff() async {
    await assertBecomes(
      'Iterable<int> f(List<int> xs)',
      'xs.where((x) => !seen.contains(x))',
      'xs.whereNot(seen.contains)',
    );
  }

  Future<void> test_whereWithNegatedProperty() async {
    await assertBecomes(
      'Iterable<int> f(List<int> xs)',
      'xs.where((x) => !x.isEven)',
      'xs.whereNot((x) => x.isEven)',
    );
  }

  Future<void> test_whereWithNegatedCallOnComputedReceiver() async {
    await assertBecomes(
      '''
Set<int> make() => {};
Iterable<int> f(List<int> xs)''',
      'xs.where((x) => !make().contains(x))',
      'xs.whereNot((x) => make().contains(x))',
    );
  }

  Future<void> test_whereWithNegatedFunctionThatReturnsDynamic() async {
    await assertBecomes(
      '''
dynamic check(int x) => true;
Iterable<int> f(List<int> xs)''',
      'xs.where((x) => !check(x))',
      'xs.whereNot((x) => check(x))',
    );
  }

  Future<void> test_whereNotWithNegatedPredicate() async {
    await assertBecomes(
      'Iterable<int> f(List<int> xs)',
      'xs.whereNot((x) => !odd(x))',
      'xs.where(odd)',
      imported: true,
    );
  }

  Future<void> test_anyWithNegatedPredicate() async {
    await assertBecomes(
      'bool f(List<int> xs)',
      'xs.any((x) => !seen.contains(x))',
      '!xs.every(seen.contains)',
    );
  }

  Future<void> test_everyWithNegatedPredicate() async {
    await assertBecomes(
      'bool f(List<int> xs)',
      'xs.every((x) => !odd(x))',
      'xs.none(odd)',
    );
  }

  Future<void> test_noneWithNegatedPredicate() async {
    await assertBecomes(
      'bool f(List<int> xs)',
      'xs.none((x) => !odd(x))',
      'xs.every(odd)',
      imported: true,
    );
  }

  Future<void> test_negatedAnyWithNegatedPredicate() async {
    await assertBecomes(
      'bool f(List<int> xs)',
      '!xs.any((x) => !odd(x))',
      'xs.every(odd)',
    );
  }

  Future<void> test_negatedEveryWithNegatedPredicate() async {
    await assertBecomes(
      'bool f(List<int> xs)',
      '!xs.every((x) => !odd(x))',
      'xs.any(odd)',
    );
  }

  Future<void> test_negatedNoneWithNegatedPredicate() async {
    await assertBecomes(
      'bool f(List<int> xs)',
      '!xs.none((x) => !odd(x))',
      '!xs.every(odd)',
      imported: true,
    );
  }

  Future<void> test_newNegationBeforeAccessIsParenthesized() async {
    await assertReplaces(
      '${predicates}String f(List<int> xs) => xs.any((x) => !odd(x)).toString();\n',
      'xs.any((x) => !odd(x))',
      '(!xs.every(odd))',
    );
  }

  Future<void> test_nullAwareCall() async {
    await assertBecomes(
      'Iterable<int>? f(List<int>? xs)',
      'xs?.where((x) => !odd(x))',
      'xs?.whereNot(odd)',
    );
  }

  Future<void> test_negatedEvery() async {
    await assertKeeps('bool f(List<int> xs) => !xs.every(odd);\n');
  }

  Future<void> test_whereWithoutNegation() async {
    await assertKeeps('Iterable<int> f(List<int> xs) => xs.where(odd);\n');
  }

  Future<void> test_negationInsidePredicate() async {
    await assertKeeps(
      'Iterable<int> f(List<int> xs) => xs.where((x) => !odd(x) && x > 0);\n',
    );
  }

  Future<void> test_otherReceiver() async {
    await assertKeeps('''
class Checks {
  bool any(bool Function(int) test) => test(0);
}

bool f(Checks c) => !c.any(odd);
''');
  }
}
