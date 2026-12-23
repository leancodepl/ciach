/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

/// Bodies that would mean something else in a joined arm, where the switched
/// variable has the type that it is declared with.
library;

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:ciach_lints/src/merge_identical_switch_arms.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(MergeIdenticalSwitchArmsKeptTypesTest);
  });
}

@reflectiveTest
class MergeIdenticalSwitchArmsKeptTypesTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = MergeIdenticalSwitchArms();
    super.setUp();
  }

  /// `int() || double()` leaves `o` an `Object`, which has no `abs`.
  Future<void> test_bodiesThatReadTheSwitchedVariableWithOtherTypes() async {
    await assertNoDiagnostics('''
num f(Object o) => switch (o) {
  int() => o.abs(),
  double() => o.abs(),
  _ => 0,
};
''');
  }

  Future<void> test_statementsThatReadItWithOtherTypes() async {
    await assertNoDiagnostics('''
void f(Object o) {
  switch (o) {
    case int():
      print('number');
      print(o.abs());
    case double():
      print('number');
      print(o.abs());
    default:
      print('other');
  }
}
''');
  }

  Future<void> test_bodiesThatReadTheSwitchedFieldWithOtherTypes() async {
    await assertNoDiagnostics('''
class Box {
  Box(this._value);
  final Object _value;
}

num f(Box box) => switch (box._value) {
  int() => box._value.abs(),
  double() => box._value.abs(),
  _ => 0,
};
''');
  }

  /// The arms call different members: `name` of `int` and `name` of
  /// `Object`.
  Future<void> test_wildcardArmThatReadsItWithOtherType() async {
    await assertNoDiagnostics('''
extension on int {
  String get name => 'int';
}

extension on Object {
  String get name => 'object';
}

String f(Object o) => switch (o) {
  int() => o.name,
  _ => o.name,
};
''');
  }

  Future<void> test_argumentOfANarrowerTypeThanDeclared() async {
    await assertNoDiagnostics('''
void show(num value) {}

void f(Object o) => switch (o) {
  int() => show(o),
  double() => show(o),
  _ => null,
};
''');
  }

  /// `show` prints `int` or `double`, and `Object` after a merge.
  Future<void> test_argumentThatGivesACallItsTypeArgument() async {
    await assertNoDiagnostics('''
void show<T>(T value) => print(T);

void f(Object o) => switch (o) {
  int() => show(o),
  double() => show(o),
  _ => null,
};
''');
  }

  /// `3.remainder(o)` is an `int`, and a `num` after a merge.
  Future<void> test_argumentThatGivesANumOperationItsType() async {
    await assertNoDiagnostics('''
int f<T extends int>(num o) => switch (o) {
  T() => 3.remainder(o),
  int() => 3.remainder(o),
  _ => 0,
};
''');
  }

  Future<void> test_variableInAList() async {
    await assertNoDiagnostics('''
List<Object> f(Object o) => switch (o) {
  int() => [o],
  double() => [o],
  _ => [],
};
''');
  }

  Future<void> test_hashCodeOfANarrowerType() async {
    await assertNoDiagnostics('''
class A {
  @override
  Never get hashCode => throw 0;
}

class B extends A {}

class C extends A {}

int f(Object o) => switch (o) {
  B() => o.hashCode,
  C() => o.hashCode,
  _ => throw 0,
};
''');
  }

  Future<void> test_runtimeTypeOfANarrowerType() async {
    await assertNoDiagnostics('''
class A {
  @override
  Never get runtimeType => throw 0;
}

class B extends A {}

class C extends A {}

Type f(Object o) => switch (o) {
  B() => o.runtimeType,
  C() => o.runtimeType,
  _ => throw 0,
};
''');
  }

  Future<void> test_toStringOfANarrowerType() async {
    await assertNoDiagnostics('''
class A {
  @override
  Never toString() => throw 0;
}

class B extends A {}

class C extends A {}

String f(Object o) => switch (o) {
  B() => o.toString(),
  C() => o.toString(),
  _ => throw 0,
};
''');
  }

  Future<void> test_toStringWithAnArgument() async {
    await assertNoDiagnostics(r'''
class A {
  @override
  String toString([int width = 0]) => '$width';
}

class B extends A {}

class C extends A {}

String f(Object o) => switch (o) {
  B() => o.toString(1),
  C() => o.toString(1),
  _ => '',
};
''');
  }

  /// The members have the types of `hashCode`, `runtimeType` and `toString()`,
  /// but `Object` doesn't have them.
  Future<void> test_membersThatObjectDoesNotHave() async {
    await assertNoDiagnostics('''
class A {
  int get size => 0;
  Type get type => A;
  String show() => '';
}

class B extends A {}

class C extends A {}

int size(Object o) => switch (o) {
  B() => o.size,
  C() => o.size,
  _ => 0,
};

Type type(Object o) => switch (o) {
  B() => o.type,
  C() => o.type,
  _ => A,
};

String show(Object o) => switch (o) {
  B() => o.show(),
  C() => o.show(),
  _ => '',
};
''');
  }

  /// `o = []` creates a `List<int>`, and a `List<dynamic>` after a merge.
  Future<void> test_statementsThatAssignTheSwitchedVariable() async {
    await assertNoDiagnostics('''
void f(Object o) {
  switch ((o)) {
    case List<int>():
      o = [];
    case Iterable<int>():
      o = [];
  }
  print(o);
}
''');
  }

  Future<void> test_expressionsThatAssignTheSwitchedVariable() async {
    await assertNoDiagnostics('''
Object f(Object o) => switch (o) {
  List<int>(length: 1) || List<int>(length: 2) => o = [],
  Iterable<int>(length: 1) || Iterable<int>(length: 2) => o = [],
  _ => o,
};
''');
  }
}
