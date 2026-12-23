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

  /// Checks that the first occurrence of [record] in [code] is flagged, and
  /// nothing else.
  Future<void> assertFlags(String code, String record) async {
    await assertDiagnostics(code, [lint(code.indexOf(record), record.length)]);
  }

  Future<void> test_functionReturningPositionalRecordIsFlagged() async {
    await assertFlags('''
(int, int) f() => (1, 2);
''', '(int, int)');
  }

  Future<void> test_nullablePositionalRecordIsFlagged() async {
    await assertFlags('''
(int, int)? f() => null;
''', '(int, int)?');
  }

  Future<void> test_singlePositionalFieldIsFlagged() async {
    await assertFlags('''
(int,) f() => (1,);
''', '(int,)');
  }

  Future<void> test_mixOfNamedAndPositionalFieldsIsFlagged() async {
    await assertFlags('''
(int, {int end}) f() => (1, end: 2);
''', '(int, {int end})');
  }

  Future<void> test_methodIsFlagged() async {
    await assertFlags('''
class A {
  (int, int) f() => (1, 2);
}
''', '(int, int)');
  }

  Future<void> test_staticMethodIsFlagged() async {
    await assertFlags('''
class A {
  static (int, int) f() => (1, 2);
}
''', '(int, int)');
  }

  Future<void> test_getterIsFlagged() async {
    await assertFlags('''
class A {
  (int, int) get pair => (1, 2);
}
''', '(int, int)');
  }

  Future<void> test_topLevelGetterIsFlagged() async {
    await assertFlags('''
(int, int) get pair => (1, 2);
''', '(int, int)');
  }

  Future<void> test_operatorIsFlagged() async {
    await assertFlags('''
class A {
  (int, int) operator -() => (1, 2);
}
''', '(int, int)');
  }

  Future<void> test_abstractMethodIsFlagged() async {
    await assertFlags('''
abstract class A {
  (int, int) f();
}
''', '(int, int)');
  }

  Future<void> test_extensionMethodIsFlagged() async {
    await assertFlags('''
extension on int {
  (int, int) f() => (this, this);
}
''', '(int, int)');
  }

  Future<void> test_localFunctionIsFlagged() async {
    await assertFlags('''
void f() {
  (int, int) g() => (1, 2);
  print(g());
}
''', '(int, int)');
  }

  Future<void> test_syncStarElementIsFlagged() async {
    await assertFlags('''
Iterable<(int, int)> f() sync* {
  yield (1, 2);
}
''', '(int, int)');
  }

  Future<void> test_asyncStarElementIsFlagged() async {
    await assertFlags('''
Stream<(int, int)> f() async* {
  yield (1, 2);
}
''', '(int, int)');
  }

  Future<void> test_futureIsFlagged() async {
    await assertFlags('''
Future<(int, int)> f() async => (1, 2);
''', '(int, int)');
  }

  Future<void> test_listAndSetAreFlagged() async {
    await assertDiagnostics(
      '''
List<(int, int)> f() => [(1, 2)];
Set<(int, int)> g() => {(1, 2)};
''',
      [lint(5, 10), lint(38, 10)],
    );
  }

  Future<void> test_futureOfListIsFlagged() async {
    await assertFlags('''
Future<List<(int, int)>> f() async => [(1, 2)];
''', '(int, int)');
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
    await assertDiagnostics(
      '''
abstract class A {
  (int, int) f();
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
''',
      [lint(21, 10)],
    );
  }

  Future<void> test_recordInAnyGenericTypeIsFlagged() async {
    const code = '''
class Box<T> {}

Map<String, (int, int)> f() => {};
Iterator<(int, int)> g() => throw 0;
Box<(int, int)> h() => Box();
''';
    final records = RegExp(r'\(int, int\)').allMatches(code);
    await assertDiagnostics(code, [
      for (final record in records)
        lint(record.start, record.end - record.start),
    ]);
  }

  Future<void> test_eachRecordInATypeIsFlagged() async {
    const code = '''
Map<(int, int), (String, String)> f() => {};
''';
    await assertDiagnostics(code, [
      lint(code.indexOf('(int, int)'), 10),
      lint(code.indexOf('(String, String)'), 16),
    ]);
  }

  Future<void> test_recordInARecordIsFlagged() async {
    const code = '''
({(int, int) pair}) f() => (pair: (1, 2));
((int, int), String) g() => ((1, 2), '');
''';
    await assertDiagnostics(code, [
      lint(code.indexOf('(int, int) pair'), 10),
      lint(code.indexOf('((int, int), String)'), 20),
      lint(code.indexOf('(int, int), String'), 10),
    ]);
  }

  Future<void> test_returnTypeOfAFunctionTypeIsFlagged() async {
    await assertFlags('''
(int, int) Function() f() => () => (1, 2);
''', '(int, int)');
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
