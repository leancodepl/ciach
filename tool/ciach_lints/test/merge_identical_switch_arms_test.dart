/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:checks/checks.dart';
import 'package:ciach_lints/src/merge_identical_switch_arms.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(MergeIdenticalSwitchArmsTest);
  });
}

@reflectiveTest
class MergeIdenticalSwitchArmsTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = MergeIdenticalSwitchArms();
    super.setUp();
  }

  /// Checks that the arm [flagged] in [code] is flagged with [advice] in the
  /// correction, and that the fix turns [code] into [fixed], which compiles
  /// and leaves nothing for the lint to flag.
  Future<void> assertMerges(
    String code,
    String flagged, {
    required String advice,
    required String fixed,
  }) async {
    await assertDiagnostics(code, [
      lint(code.indexOf(flagged), flagged.length, correctionContains: advice),
    ]);
    check(
      await applyFixes(
        code,
        MergeIdenticalSwitchArms.code,
        MergeSwitchArms.new,
      ),
    ).equals(fixed);
    final file = newFile('$testPackageLibPath/fixed.dart', fixed);
    check((await resolveFile(file.path)).diagnostics).isEmpty;
  }

  Future<void> test_twoArms() async {
    await assertMerges(
      '''
enum Kind { a, b, c }

int f(Kind k) => switch (k) {
  Kind.a => 1,
  Kind.b => 1,
  Kind.c => 2,
};
''',
      'Kind.b => 1',
      advice: "'Kind.a || Kind.b'",
      fixed: '''
enum Kind { a, b, c }

int f(Kind k) => switch (k) {
  Kind.a || Kind.b => 1,
  Kind.c => 2,
};
''',
    );
  }

  Future<void> test_threeArms() async {
    await assertMerges(
      '''
enum Kind { a, b, c, d }

int f(Kind k) => switch (k) {
  .a => 1,
  .b => 1,
  .c => 1,
  .d => 2,
};
''',
      '.b => 1',
      advice: "'.a || .b || .c'",
      fixed: '''
enum Kind { a, b, c, d }

int f(Kind k) => switch (k) {
  .a || .b || .c => 1,
  .d => 2,
};
''',
    );
  }

  Future<void> test_bodiesThatDifferOnlyInComments() async {
    await assertMerges(
      '''
int f(int n) => switch (n) {
  0 => 1 + 1, // Zero.
  1 => 1 /* One. */ + 1,
  _ => 0,
};
''',
      '1 => 1 /* One. */ + 1',
      advice: "'0 || 1'",
      fixed: '''
int f(int n) => switch (n) {
  0 || 1 => 1 /* One. */ + 1,
  _ => 0,
};
''',
    );
  }

  Future<void> test_runThatEndsWithWildcard() async {
    await assertMerges(
      '''
int f(int n) => switch (n) {
  0 => 1,
  1 => 2,
  2 => 2,
  _ => 2,
};
''',
      '2 => 2',
      advice: 'removing the arms before the last one',
      fixed: '''
int f(int n) => switch (n) {
  0 => 1,
  _ => 2,
};
''',
    );
  }

  Future<void> test_sameVariables() async {
    await assertMerges(
      '''
int f((int, int) r) => switch (r) {
  (final a, 0) => a,
  (0, final a) => a,
  _ => 0,
};
''',
      '(0, final a) => a',
      advice: "'(final a, 0) || (0, final a)'",
      fixed: '''
int f((int, int) r) => switch (r) {
  (final a, 0) || (0, final a) => a,
  _ => 0,
};
''',
    );
  }

  Future<void> test_bodiesThatReadTheSwitchedVariableWithTheSameType() async {
    await assertMerges(
      '''
int f(Object o) => switch (o) {
  int(isOdd: true) => o.abs(),
  int(isNegative: true) => o.abs(),
  _ => 0,
};
''',
      'int(isNegative: true) => o.abs()',
      advice: "'int(isOdd: true) || int(isNegative: true)'",
      fixed: '''
int f(Object o) => switch (o) {
  int(isOdd: true) || int(isNegative: true) => o.abs(),
  _ => 0,
};
''',
    );
  }

  Future<void> test_statementCases() async {
    await assertMerges(
      '''
void f(int n) {
  switch (n) {
    case 0:
      print('small');
    case 1:
      print('small');
    default:
      print('big');
  }
}
''',
      "case 1:\n      print('small');",
      advice: "'0 || 1'",
      fixed: '''
void f(int n) {
  switch (n) {
    case 0 || 1:
      print('small');
    default:
      print('big');
  }
}
''',
    );
  }

  Future<void> test_statementCaseBeforeDefault() async {
    await assertMerges(
      '''
void f(int n) {
  switch (n) {
    case 0:
      print('zero');
    case 1:
      print('other');
    default:
      print('other');
  }
}
''',
      "default:\n      print('other');",
      advice: 'removing the arms before the last one',
      fixed: '''
void f(int n) {
  switch (n) {
    case 0:
      print('zero');
    default:
      print('other');
  }
}
''',
    );
  }

  Future<void> test_differentVariables() async {
    await assertNoDiagnostics('''
int f((int, int) r) => switch (r) {
  (final a, 0) => 0,
  (0, final b) => 0,
  _ => 1,
};
''');
  }

  Future<void> test_differentVariableTypes() async {
    await assertNoDiagnostics('''
int f(Object o) => switch (o) {
  final int v => v.hashCode,
  final String v => v.hashCode,
  _ => 0,
};
''');
  }

  Future<void> test_variableInAString() async {
    await assertMerges(
      r'''
String f(Object o) => switch (o) {
  int() => '<$o>',
  double() => '<$o>',
  _ => '',
};
''',
      r"double() => '<$o>'",
      advice: "'int() || double()'",
      fixed: r'''
String f(Object o) => switch (o) {
  int() || double() => '<$o>',
  _ => '',
};
''',
    );
  }

  Future<void> test_memberCallOnEveryObject() async {
    await assertMerges(
      '''
String f(Object? o) => switch (o) {
  int() => o.toString(),
  double() => o.toString(),
  _ => '',
};
''',
      'double() => o.toString()',
      advice: "'int() || double()'",
      fixed: '''
String f(Object? o) => switch (o) {
  int() || double() => o.toString(),
  _ => '',
};
''',
    );
  }

  Future<void> test_membersOfEveryObject() async {
    await assertMerges(
      '''
void f(Object o) {
  switch (o) {
    case int():
      print((o.hashCode, o.runtimeType));
    case double():
      print((o.hashCode, o.runtimeType));
  }
}
''',
      'case double():\n      print((o.hashCode, o.runtimeType));',
      advice: "'int() || double()'",
      fixed: '''
void f(Object o) {
  switch (o) {
    case int() || double():
      print((o.hashCode, o.runtimeType));
  }
}
''',
    );
  }

  Future<void> test_argumentOfTheDeclaredType() async {
    await assertMerges(
      '''
void show(num value) {}

void f(num o) => switch (o) {
  int() => show(o),
  double() => show(o),
};
''',
      'double() => show(o)',
      advice: "'int() || double()'",
      fixed: '''
void show(num value) {}

void f(num o) => switch (o) {
  int() || double() => show(o),
};
''',
    );
  }

  Future<void> test_namedArgumentOfASupertype() async {
    await assertMerges(
      '''
String show({Object? value}) => '';

String f(num o) => switch (o) {
  int() => show(value: o),
  double() => show(value: o),
};
''',
      'double() => show(value: o)',
      advice: "'int() || double()'",
      fixed: '''
String show({Object? value}) => '';

String f(num o) => switch (o) {
  int() || double() => show(value: o),
};
''',
    );
  }

  Future<void> test_argumentOfACallWithTypeArguments() async {
    await assertMerges(
      '''
String show<T>(T value) => '';

String f(Object o) => switch (o) {
  int() => show<Object>(o),
  double() => show<Object>(o),
  _ => '',
};
''',
      'double() => show<Object>(o)',
      advice: "'int() || double()'",
      fixed: '''
String show<T>(T value) => '';

String f(Object o) => switch (o) {
  int() || double() => show<Object>(o),
  _ => '',
};
''',
    );
  }

  Future<void> test_argumentBeforeWildcard() async {
    await assertMerges(
      '''
void f(Object o) => switch (o) {
  int() => print(o),
  _ => print(o),
};
''',
      '_ => print(o)',
      advice: 'removing the arms before the last one',
      fixed: '''
void f(Object o) => switch (o) {
  _ => print(o),
};
''',
    );
  }

  Future<void>
  test_constantPatternsWhoseBodiesAssignTheSwitchedVariable() async {
    await assertMerges(
      '''
void f(int n) {
  switch (n) {
    case 0 || 1:
      n = 9;
    case 2:
      n = 9;
  }
  print(n);
}
''',
      'case 2:\n      n = 9;',
      advice: "'0 || 1 || 2'",
      fixed: '''
void f(int n) {
  switch (n) {
    case 0 || 1 || 2:
      n = 9;
  }
  print(n);
}
''',
    );
  }

  Future<void> test_guardedArm() async {
    await assertNoDiagnostics('''
int f(int n, bool enabled) => switch (n) {
  0 when enabled => 1,
  1 => 1,
  _ => 0,
};
''');
  }

  Future<void> test_differentBodies() async {
    await assertNoDiagnostics('''
int f(int n) => switch (n) {
  0 => 1,
  1 => 2,
  _ => 3,
};
''');
  }

  Future<void> test_sameBodiesApart() async {
    await assertNoDiagnostics('''
int f(int n) => switch (n) {
  0 => 1,
  1 => 2,
  2 => 1,
  _ => 3,
};
''');
  }

  Future<void> test_emptyCaseFallsThrough() async {
    await assertNoDiagnostics('''
void f(int n) {
  switch (n) {
    case 0:
    case 1:
      print('small');
    default:
      print('big');
  }
}
''');
  }
}
