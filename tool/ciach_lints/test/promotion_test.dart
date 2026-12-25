/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:checks/checks.dart';
import 'package:ciach_lints/src/avoid_empty_collection_fallback.dart';
import 'package:ciach_lints/src/promotion.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/flags.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PromotionTest);
  });
}

@reflectiveTest
class PromotionTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    // `AnalysisRuleTest` needs a rule to set up, but these tests don't run
    // one.
    rule = AvoidEmptyCollectionFallback();
    super.setUp();
  }

  /// Checks that [isPromotable] returns [expected] for the argument, without
  /// parentheses, of the one `check(…)` call in [code].
  Future<void> assertPromotable(String code, {bool expected = true}) async {
    final source = '$code\nvoid check(Object? value) {}\n';
    final unit = await resolveWithoutDiagnostics(source);
    final start = source.indexOf('check(') + 'check('.length;
    final argument = unit.unit.nodeCovering(
      offset: start,
      length: source.indexOf(')', start) - start,
    );
    check(isPromotable(argument! as Expression)).equals(expected);
  }

  Future<void> assertNotPromotable(String code) =>
      assertPromotable(code, expected: false);

  /// Returns whether [code], a function `f` with a variable `n`, assigns `n`.
  Future<bool> assignsN(String code) async {
    final unit = await resolveWithoutDiagnostics(code);
    final function = unit.unit.declarations.single as FunctionDeclaration;
    final parameter = function.functionExpression.parameters!.parameters.first;
    return assigns(function, parameter.declaredFragment!.element);
  }

  Future<void> test_onlyAssignmentIncrementAndPatternAssignVariable() async {
    const expected = {
      'void f(int n) => n = 1;': true,
      'void f(int n) => n++;': true,
      'void f(int n) => (n, _) = (1, 2);': true,
      'void f(int n, int m) => m = n;': false,
    };
    check({for (final code in expected.keys) code: await assignsN(code)})
        .deepEquals(expected);
  }

  Future<void> test_localVariableIsPromotable() async {
    await assertPromotable('''
void f(List<List<int>?> lists) {
  final xs = lists.first;
  check(xs);
}
''');
  }

  Future<void> test_parameterIsPromotable() async {
    await assertPromotable('''
void f(List<int>? xs) {
  check(xs);
}
''');
  }

  Future<void> test_namedParameterIsPromotable() async {
    await assertPromotable('''
void f({List<int>? xs}) {
  check(xs);
}
''');
  }

  Future<void> test_parameterThatItsFunctionAssignsIsPromotable() async {
    await assertPromotable('''
void f(List<int>? xs) {
  xs = xs?.toList();
  check(xs);
}
''');
  }

  Future<void> test_parameterThatAClosureAssignsIsNotPromotable() async {
    await assertNotPromotable('''
void f(List<int>? xs) {
  void reset() => xs = null;
  check(xs);
  reset();
}
''');
  }

  Future<void>
  test_parameterThatAClosureAssignsWithAPatternIsNotPromotable() async {
    await assertNotPromotable('''
void f(List<int>? xs, List<int>? ys) {
  void reset() => (xs, ys) = (null, null);
  check(xs);
  reset();
}
''');
  }

  Future<void> test_parameterReadInAClosureIsPromotable() async {
    await assertPromotable('''
void f(List<int>? xs) {
  void g() => check(xs);
  g();
}
''');
  }

  Future<void>
  test_parameterReadInAClosureAndAssignedByItsFunctionIsPromotable() async {
    await assertPromotable('''
void f(List<int>? xs) {
  void g() => check(xs);
  xs = null;
  g();
}
''');
  }

  Future<void>
  test_parameterThatTheReadingClosureAssignsIsNotPromotable() async {
    await assertNotPromotable('''
void f(List<int>? xs) {
  void g() {
    xs = xs?.toList();
    check(xs);
  }

  g();
}
''');
  }

  Future<void> test_closureParameterThatTheClosureAssignsIsPromotable() async {
    await assertPromotable('''
void f(List<List<int>?> lists) {
  lists.forEach((xs) {
    xs = xs?.toList();
    check(xs);
  });
}
''');
  }

  Future<void> test_methodParameterThatTheMethodAssignsIsPromotable() async {
    await assertPromotable('''
class A {
  void f(List<int>? xs) {
    xs = xs?.toList();
    check(xs);
  }
}
''');
  }

  Future<void>
  test_constructorParameterThatTheConstructorAssignsIsPromotable() async {
    await assertPromotable('''
class A {
  A(List<int>? xs) {
    xs = xs?.toList();
    check(xs);
  }
}
''');
  }

  Future<void> test_privateFinalFieldIsPromotable() async {
    await assertPromotable('''
class A {
  A(this._items);

  final List<int>? _items;

  void f() => check(_items);
}
''');
  }

  Future<void> test_privateFinalFieldOfThisIsPromotable() async {
    await assertPromotable('''
class A {
  A(this._items);

  final List<int>? _items;

  void f() => check(this._items);
}
''');
  }

  Future<void> test_privateFinalFieldsOfAParameterArePromotable() async {
    await assertPromotable('''
class B {
  B(this._items);

  final List<int>? _items;
}

class A {
  A(this._b);

  final B _b;
}

void f(A a) => check(a._b._items);
''');
  }

  Future<void>
  test_privateFinalFieldOfAParameterThatAClosureAssignsIsNotPromotable() async {
    await assertNotPromotable('''
class A {
  A(this._items);

  final List<int>? _items;
}

void f(A a) {
  void reset() => a = A(null);
  check(a._items);
  reset();
}
''');
  }

  Future<void> test_privateFinalFieldOfAPublicFieldIsNotPromotable() async {
    await assertNotPromotable('''
class B {
  B(this._items);

  final List<int>? _items;
}

class A {
  A(this.b);

  final B b;
}

void f(A a) => check(a.b._items);
''');
  }

  Future<void> test_privateFieldThatIsNotFinalIsNotPromotable() async {
    await assertNotPromotable('''
class A {
  List<int>? _items;

  void f() => check(_items);
}
''');
  }

  Future<void> test_privateGetterIsNotPromotable() async {
    await assertNotPromotable('''
class A {
  List<int>? get _items => null;

  void f() => check(_items);
}
''');
  }

  Future<void> test_publicFinalFieldOfAParameterIsNotPromotable() async {
    await assertNotPromotable('''
class A {
  A(this.items);

  final List<int>? items;
}

void f(A a) => check(a.items);
''');
  }

  Future<void> test_publicFinalFieldOfThisIsNotPromotable() async {
    await assertNotPromotable('''
class A {
  A(this.items);

  final List<int>? items;

  void f() => check(this.items);
}
''');
  }

  Future<void> test_nullAwareReadOfAPrivateFinalFieldIsNotPromotable() async {
    await assertNotPromotable('''
class A {
  A(this._items);

  final List<int>? _items;
}

void f(A? a) => check(a?._items);
''');
  }
}
