/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:ciach_lints/src/prefer_named_record_fields_in_return_types.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/flags.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferNamedRecordFieldsInReturnTypesTest);
  });
}

@reflectiveTest
class PreferNamedRecordFieldsInReturnTypesTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = PreferNamedRecordFieldsInReturnTypes();
    super.setUp();
  }

  Future<void> test_functionReturningPositionalRecordIsFlagged() async {
    await assertDiagnosticsInRanges('''
[!(int, int)!] f() => (1, 2);
''');
  }

  Future<void> test_nullablePositionalRecordIsFlagged() async {
    await assertDiagnosticsInRanges('''
[!(int, int)?!] f() => null;
''');
  }

  Future<void> test_singlePositionalFieldIsFlagged() async {
    await assertDiagnosticsInRanges('''
[!(int,)!] f() => (1,);
''');
  }

  Future<void> test_mixOfNamedAndPositionalFieldsIsFlagged() async {
    await assertDiagnosticsInRanges('''
[!(int, {int end})!] f() => (1, end: 2);
''');
  }

  Future<void> test_methodIsFlagged() async {
    await assertDiagnosticsInRanges('''
class A {
  [!(int, int)!] f() => (1, 2);
}
''');
  }

  Future<void> test_staticMethodIsFlagged() async {
    await assertDiagnosticsInRanges('''
class A {
  static [!(int, int)!] f() => (1, 2);
}
''');
  }

  Future<void> test_getterIsFlagged() async {
    await assertDiagnosticsInRanges('''
class A {
  [!(int, int)!] get pair => (1, 2);
}
''');
  }

  Future<void> test_topLevelGetterIsFlagged() async {
    await assertDiagnosticsInRanges('''
[!(int, int)!] get pair => (1, 2);
''');
  }

  Future<void> test_operatorIsFlagged() async {
    await assertDiagnosticsInRanges('''
class A {
  [!(int, int)!] operator -() => (1, 2);
}
''');
  }

  Future<void> test_abstractMethodIsFlagged() async {
    await assertDiagnosticsInRanges('''
abstract class A {
  [!(int, int)!] f();
}
''');
  }

  Future<void> test_extensionMethodIsFlagged() async {
    await assertDiagnosticsInRanges('''
extension on int {
  [!(int, int)!] f() => (this, this);
}
''');
  }

  Future<void> test_localFunctionIsFlagged() async {
    await assertDiagnosticsInRanges('''
void f() {
  [!(int, int)!] g() => (1, 2);
  print(g());
}
''');
  }

  Future<void> test_syncStarElementIsFlagged() async {
    await assertDiagnosticsInRanges('''
Iterable<[!(int, int)!]> f() sync* {
  yield (1, 2);
}
''');
  }

  Future<void> test_asyncStarElementIsFlagged() async {
    await assertDiagnosticsInRanges('''
Stream<[!(int, int)!]> f() async* {
  yield (1, 2);
}
''');
  }

  Future<void> test_futureIsFlagged() async {
    await assertDiagnosticsInRanges('''
Future<[!(int, int)!]> f() async => (1, 2);
''');
  }

  Future<void> test_listAndSetAreFlagged() async {
    await assertDiagnosticsInRanges('''
List</*[0*/(int, int)/*0]*/> f() => [(1, 2)];
Set</*[1*/(int, int)/*1]*/> g() => {(1, 2)};
''');
  }

  Future<void> test_futureOfListIsFlagged() async {
    await assertDiagnosticsInRanges('''
Future<List<[!(int, int)!]>> f() async => [(1, 2)];
''');
  }

  Future<void> test_namedFieldsAreKept() async {
    await assertNoDiagnostics('''
({int start, int end}) f() => (start: 1, end: 2);
Iterable<({int start, int end})> g() sync* {
  yield (start: 1, end: 2);
}
''');
  }

  Future<void> test_overrideIsKeptAndOverriddenMethodIsFlagged() async {
    await assertDiagnosticsInRanges('''
abstract class A {
  [!(int, int)!] f();
}

class B extends A {
  @override
  (int, int) f() => (1, 2);
}

class C implements A {
  @override
  (int, int) f() => (1, 2);
}

mixin M on A {
  @override
  (int, int) f() => (1, 2);
}
''');
  }

  Future<void> test_recordInAnyGenericTypeIsFlagged() async {
    await assertDiagnosticsInRanges('''
class Box<T> {}

Map<String, /*[0*/(int, int)/*0]*/> f() => {};
Iterator</*[1*/(int, int)/*1]*/> g() => throw 0;
Box</*[2*/(int, int)/*2]*/> h() => Box();
''');
  }

  Future<void> test_eachRecordInATypeIsFlagged() async {
    await assertDiagnosticsInRanges('''
Map</*[0*/(int, int)/*0]*/, /*[1*/(String, String)/*1]*/> f() => {};
''');
  }

  Future<void> test_recordInARecordIsFlagged() async {
    await assertDiagnosticsInRanges('''
({/*[0*/(int, int)/*0]*/ pair}) f() => (pair: (1, 2));
/*[1*/(/*[2*/(int, int)/*2]*/, String)/*1]*/ g() => ((1, 2), '');
''');
  }

  Future<void> test_returnTypeOfAFunctionTypeIsFlagged() async {
    await assertDiagnosticsInRanges('''
[!(int, int)!] Function() f() => () => (1, 2);
''');
  }

  Future<void> test_parameterOfAFunctionTypeIsKept() async {
    await assertNoDiagnostics('''
void Function((int, int) pair) f() => (pair) {};
bool Function((int, int)) Function() g() => () => (pair) => true;
''');
  }

  Future<void> test_parameterAndFieldAreKept() async {
    await assertNoDiagnostics('''
class A {
  final (int, int) pair = (1, 2);

  void f((int, int) pair) {}
}
''');
  }

  Future<void> test_inferredReturnTypeIsKept() async {
    await assertNoDiagnostics('''
final f = () => (1, 2);
''');
  }
}
