/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:ciach_lints/src/prefer_iterable_where.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/collection.dart';
import 'support/fixes.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferIterableWhereTest);
  });
}

/// `nonNulls` from `dart:core`, which the SDK of the tests lacks.
const _nonNulls = '''
extension NullableIterableExtensions<T extends Object> on Iterable<T?> {
  Iterable<T> get nonNulls => whereType<T>();
}
''';

@reflectiveTest
class PreferIterableWhereTest() extends FixTest {
  @override
  void setUp() {
    rule = PreferIterableWhere();
    super.setUp();
    addCollectionPackage();
  }

  @override
  FixProducer get fix => ReplaceWithWhere.new;

  /// Checks that [flagged], returned by a function with [signature], is
  /// replaced with [replacement] by the rule and its fix, which adds
  /// [addedImport]. The function follows [predicates].
  Future<void> assertBecomes(
    String signature,
    String flagged,
    String replacement, {
    String addedImport = '',
  }) => assertReplaces(
    '$predicates$signature => $flagged;\n',
    flagged,
    replacement,
    addedImport: addedImport,
  );

  Future<void> assertKeeps(String snippet) =>
      assertNoDiagnostics('$predicates$snippet');

  Future<void> test_listThatFiltersBecomesWhereAndToList() async {
    await assertBecomes(
      'List<int> f(List<int> xs)',
      '[for (final x in xs) if (x > 0) x]',
      'xs.where((x) => x > 0).toList()',
    );
  }

  Future<void> test_setThatFiltersBecomesWhereAndToSet() async {
    await assertBecomes(
      'Set<int> f(List<int> xs)',
      '{for (final x in xs) if (x > 0) x}',
      'xs.where((x) => x > 0).toSet()',
    );
  }

  Future<void> test_typeArgumentThatEqualsTheElementTypeIsDropped() async {
    await assertBecomes(
      'List<int> f(List<int> xs)',
      '<int>[for (final x in xs) if (x > 0) x]',
      'xs.where((x) => x > 0).toList()',
    );
  }

  Future<void> test_conditionThatOnlyCallsAFunctionBecomesATearOff() async {
    await assertBecomes(
      'List<int> f(Iterable<int> xs)',
      '[for (final x in xs) if (odd(x)) x]',
      'xs.where(odd).toList()',
    );
  }

  Future<void> test_conditionThatOnlyCallsAMethodBecomesATearOff() async {
    await assertBecomes(
      'Set<int> f(List<int> xs)',
      '{for (final x in xs) if (seen.contains(x)) x}',
      'xs.where(seen.contains).toSet()',
    );
  }

  Future<void> test_methodOfAComputedReceiverStaysInAFunction() async {
    await assertBecomes(
      '''
Set<int> make() => {};
List<int> f(List<int> xs)''',
      '[for (final x in xs) if (make().contains(x)) x]',
      'xs.where((x) => make().contains(x)).toList()',
    );
  }

  Future<void> test_functionOfADynamicElementStaysInAFunction() async {
    await assertBecomes(
      'List<dynamic> f(List<dynamic> xs)',
      '[for (final x in xs) if (odd(x)) x]',
      'xs.where((x) => odd(x)).toList()',
    );
  }

  Future<void> test_negatedConditionBecomesWhereNot() async {
    await assertBecomes(
      'List<int> f(List<int> xs)',
      '[for (final x in xs) if (!seen.contains(x)) x]',
      'xs.whereNot(seen.contains).toList()',
      addedImport: collectionImport,
    );
  }

  Future<void> test_negatedParenthesizedConditionLosesTheParentheses() async {
    await assertBecomes(
      'List<int> f(List<int> xs)',
      '[for (final x in xs) if (!(x > 0 && x < 9)) x]',
      'xs.whereNot((x) => x > 0 && x < 9).toList()',
      addedImport: collectionImport,
    );
  }

  Future<void> test_iterableWithALooseOperatorIsParenthesized() async {
    await assertBecomes(
      'List<int> f(List<int>? a, List<int> b)',
      '[for (final x in a ?? b) if (x > 0) x]',
      '(a ?? b).where((x) => x > 0).toList()',
    );
  }

  Future<void> test_typeTestBecomesWhereType() async {
    await assertBecomes(
      'List<String> f(List<Object> xs)',
      '[for (final x in xs) if (x is String) x]',
      'xs.whereType<String>().toList()',
    );
  }

  Future<void> test_typeTestInASetBecomesWhereType() async {
    await assertBecomes(
      'Set<List<int>> f(List<Object> xs)',
      '{for (final x in xs) if (x is List<int>) x}',
      'xs.whereType<List<int>>().toSet()',
    );
  }

  Future<void> test_nullTestBecomesNonNulls() async {
    await assertBecomes(
      '${_nonNulls}List<int> f(List<int?> xs)',
      '[for (final x in xs) if (x != null) x]',
      'xs.nonNulls.toList()',
    );
  }

  Future<void> test_nullTestWithNullFirstBecomesNonNulls() async {
    await assertBecomes(
      '${_nonNulls}Set<int> f(List<int?> xs)',
      '{for (final x in xs) if (null != x) x}',
      'xs.nonNulls.toSet()',
    );
  }

  Future<void> test_nullTestOfALooseOperatorIsParenthesized() async {
    await assertBecomes(
      '${_nonNulls}List<int> f(List<int?>? a, List<int?> b)',
      '[for (final x in a ?? b) if (x != null) x]',
      '(a ?? b).nonNulls.toList()',
    );
  }

  /// `xs.nonNulls.toList()` would be a `List<int>`, and adding `null` to it
  /// would throw.
  Future<void> test_nullTestInAListOfNullableElementsBecomesWhere() async {
    await assertBecomes(
      'List<int?> f(List<int?> xs)',
      '[for (final x in xs) if (x != null) x]',
      'xs.where((x) => x != null).toList()',
    );
  }

  /// `xs.nonNulls.toList()` would be a `List<Object>`.
  Future<void> test_nullTestOfADynamicElementBecomesWhere() async {
    await assertBecomes(
      'List<dynamic> f(List<dynamic> xs)',
      '[for (final x in xs) if (x != null) x]',
      'xs.where((x) => x != null).toList()',
    );
  }

  /// `xs.nonNulls.toList()` would be a `List<int>`, and adding a `double` to
  /// it would throw.
  Future<void> test_nullTestThatTheContextWidensIsKept() async {
    await assertKeeps(
      'List<num> f(List<int?> xs) => [for (final x in xs) if (x != null) x];\n',
    );
  }

  /// `nonNulls` needs elements whose type without `?` can't be `null`, and
  /// `T` can be `int?`.
  Future<void> test_nullTestOfATypeParameterIsKept() async {
    await assertKeeps(
      '${_nonNulls}List<T> f<T>(List<T?> xs) => [for (final x in xs) if (x != null) x];\n',
    );
  }

  Future<void> test_nullTestOfAnotherVariableBecomesWhere() async {
    await assertBecomes(
      'List<int> f(List<int> xs, Object? y)',
      '[for (final x in xs) if (y != null) x]',
      'xs.where((x) => y != null).toList()',
    );
  }

  Future<void> test_typeTestOfAnotherVariableBecomesWhere() async {
    await assertBecomes(
      'List<int> f(List<int> xs, Object y)',
      '[for (final x in xs) if (y is int) x]',
      'xs.where((x) => y is int).toList()',
    );
  }

  Future<void> test_negatedTypeTestBecomesWhere() async {
    await assertBecomes(
      'List<Object> f(List<Object> xs)',
      '[for (final x in xs) if (x is! int) x]',
      'xs.where((x) => x is! int).toList()',
    );
  }

  /// `where` only filters, so this would need a `map` as well.
  Future<void> test_literalThatMapsTheElementIsKept() async {
    await assertKeeps(
      'List<int> f(List<int> xs) => [for (final x in xs) if (x > 0) x + 1];\n',
    );
  }

  /// The literal keeps every element of `xs` and replaces some of them, which
  /// `where` can't do.
  Future<void> test_literalWithAnElseIsKept() async {
    await assertKeeps(
      'List<int> f(List<int> xs) => [for (final x in xs) if (x > 0) x else 0];\n',
    );
  }

  /// The literal would have to stay, as in `[0, ...xs.where((x) => x > 0)]`.
  Future<void> test_literalWithAnotherElementIsKept() async {
    await assertKeeps(
      'List<int> f(List<int> xs) => [0, for (final x in xs) if (x > 0) x];\n',
    );
  }

  /// `xs.where((x) => x > 0).toList()` would be a `List<int>`, and adding a
  /// `double` to it would throw.
  Future<void> test_literalThatTheContextWidensIsKept() async {
    await assertKeeps(
      'List<num> f(List<int> xs) => [for (final x in xs) if (x > 0) x];\n',
    );
  }

  /// `xs.where((x) => x > 0).toList()` would be a `List<int>`.
  Future<void> test_literalWithAWiderTypeArgumentIsKept() async {
    await assertKeeps(
      'List<num> f(List<int> xs) => <num>[for (final x in xs) if (x > 0) x];\n',
    );
  }

  /// `xs.whereType<String>().toList()` would be a `List<String>`, and adding
  /// another object to it would throw.
  Future<void> test_typeTestThatTheContextWidensIsKept() async {
    await assertKeeps(
      'List<Object> f(List<Object> xs) => [for (final x in xs) if (x is String) x];\n',
    );
  }

  Future<void> test_mapLiteralIsKept() async {
    await assertKeeps(
      'Map<int, int> f(List<int> xs) => {for (final x in xs) if (x > 0) x: x};\n',
    );
  }

  /// The declared type makes this a `List<num>`, but
  /// `xs.where((x) => x > 0).toList()` would be a `List<int>`.
  Future<void> test_loopVariableWithATypeIsKept() async {
    await assertKeeps(
      'List<num> f(List<int> xs) => [for (final num x in xs) if (x > 0) x];\n',
    );
  }

  /// The literal has the changed `x`, but `where` would give the element of
  /// `xs`.
  Future<void> test_loopVariableThatIsNotFinalIsKept() async {
    await assertKeeps(
      'List<int> f(List<int> xs) => [for (var x in xs) if ((x = x + 1) > 0) x];\n',
    );
  }

  /// The function that `where` takes returns a `bool`, so it can't `await`.
  Future<void> test_conditionWithAnAwaitIsKept() async {
    await assertKeeps('''
Future<bool> check(int x) async => x > 0;
Future<List<int>> f(List<int> xs) async =>
    [for (final x in xs) if (await check(x)) x];
''');
  }

  /// `xs` is a `Stream`, whose `toList` returns a `Future`.
  Future<void> test_awaitForIsKept() async {
    await assertKeeps('''
Future<List<int>> f(Stream<int> xs) async =>
    [await for (final x in xs) if (x > 0) x];
''');
  }

  /// `x case > 0` isn't an expression, so a function can't return it.
  Future<void> test_ifCaseIsKept() async {
    await assertKeeps(
      'List<int> f(List<int> xs) => [for (final x in xs) if (x case > 0) x];\n',
    );
  }

  /// The fix would delete the comment.
  Future<void> test_literalWithACommentIsKept() async {
    await assertKeeps('''
List<int> f(List<int> xs) => [
  // Only the positive ones.
  for (final x in xs) if (x > 0) x,
];
''');
  }
}
