/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:ciach_lints/src/merge_identical_switch_arms.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(MergeIdenticalSwitchArmsTest);
  });
}

@reflectiveTest
class MergeIdenticalSwitchArmsTest() extends FixTest {
  @override
  void setUp() {
    rule = MergeIdenticalSwitchArms();
    super.setUp();
  }

  @override
  FixProducer get fix => MergeSwitchArms.new;

  Future<void> test_twoArms() async {
    await assertFlagsAndFixes(
      '''
enum Kind { a, b, c }

int f(Kind k) => switch (k) {
  Kind.a => 1,
  Kind.b => 1,
  Kind.c => 2,
};
''',
      'Kind.b => 1',
      correctionContains: "'Kind.a || Kind.b'",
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
    await assertFlagsAndFixes(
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
      correctionContains: "'.a || .b || .c'",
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
    await assertFlagsAndFixes(
      '''
int f(int n) => switch (n) {
  0 => 1 + 1, // Zero.
  1 => 1 /* One. */ + 1,
  _ => 0,
};
''',
      '1 => 1 /* One. */ + 1',
      correctionContains: "'0 || 1'",
      fixed: '''
int f(int n) => switch (n) {
  0 || 1 => 1 /* One. */ + 1,
  _ => 0,
};
''',
    );
  }

  Future<void> test_runThatEndsWithWildcard() async {
    await assertFlagsAndFixes(
      '''
int f(int n) => switch (n) {
  0 => 1,
  1 => 2,
  2 => 2,
  _ => 2,
};
''',
      '2 => 2',
      correctionContains: 'removing the arms before the last one',
      fixed: '''
int f(int n) => switch (n) {
  0 => 1,
  _ => 2,
};
''',
    );
  }

  Future<void> test_sameVariables() async {
    await assertFlagsAndFixes(
      '''
int f((int, int) r) => switch (r) {
  (final a, 0) => a,
  (0, final a) => a,
  _ => 0,
};
''',
      '(0, final a) => a',
      correctionContains: "'(final a, 0) || (0, final a)'",
      fixed: '''
int f((int, int) r) => switch (r) {
  (final a, 0) || (0, final a) => a,
  _ => 0,
};
''',
    );
  }

  Future<void> test_bodiesThatReadTheSwitchedVariableWithTheSameType() async {
    await assertFlagsAndFixes(
      '''
int f(Object o) => switch (o) {
  int(isOdd: true) => o.abs(),
  int(isNegative: true) => o.abs(),
  _ => 0,
};
''',
      'int(isNegative: true) => o.abs()',
      correctionContains: "'int(isOdd: true) || int(isNegative: true)'",
      fixed: '''
int f(Object o) => switch (o) {
  int(isOdd: true) || int(isNegative: true) => o.abs(),
  _ => 0,
};
''',
    );
  }

  Future<void> test_statementCases() async {
    await assertFlagsAndFixes(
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
      correctionContains: "'0 || 1'",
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
    await assertFlagsAndFixes(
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
      correctionContains: 'removing the arms before the last one',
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
    await assertFlagsAndFixes(
      r'''
String f(Object o) => switch (o) {
  int() => '<$o>',
  double() => '<$o>',
  _ => '',
};
''',
      r"double() => '<$o>'",
      correctionContains: "'int() || double()'",
      fixed: r'''
String f(Object o) => switch (o) {
  int() || double() => '<$o>',
  _ => '',
};
''',
    );
  }

  Future<void> test_memberCallOnEveryObject() async {
    await assertFlagsAndFixes(
      '''
String f(Object? o) => switch (o) {
  int() => o.toString(),
  double() => o.toString(),
  _ => '',
};
''',
      'double() => o.toString()',
      correctionContains: "'int() || double()'",
      fixed: '''
String f(Object? o) => switch (o) {
  int() || double() => o.toString(),
  _ => '',
};
''',
    );
  }

  Future<void> test_membersOfEveryObject() async {
    await assertFlagsAndFixes(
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
      correctionContains: "'int() || double()'",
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
    await assertFlagsAndFixes(
      '''
void show(num value) {}

void f(num o) => switch (o) {
  int() => show(o),
  double() => show(o),
};
''',
      'double() => show(o)',
      correctionContains: "'int() || double()'",
      fixed: '''
void show(num value) {}

void f(num o) => switch (o) {
  int() || double() => show(o),
};
''',
    );
  }

  Future<void> test_namedArgumentOfASupertype() async {
    await assertFlagsAndFixes(
      '''
String show({Object? value}) => '';

String f(num o) => switch (o) {
  int() => show(value: o),
  double() => show(value: o),
};
''',
      'double() => show(value: o)',
      correctionContains: "'int() || double()'",
      fixed: '''
String show({Object? value}) => '';

String f(num o) => switch (o) {
  int() || double() => show(value: o),
};
''',
    );
  }

  Future<void> test_argumentOfACallWithTypeArguments() async {
    await assertFlagsAndFixes(
      '''
String show<T>(T value) => '';

String f(Object o) => switch (o) {
  int() => show<Object>(o),
  double() => show<Object>(o),
  _ => '',
};
''',
      'double() => show<Object>(o)',
      correctionContains: "'int() || double()'",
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
    await assertFlagsAndFixes(
      '''
void f(Object o) => switch (o) {
  int() => print(o),
  _ => print(o),
};
''',
      '_ => print(o)',
      correctionContains: 'removing the arms before the last one',
      fixed: '''
void f(Object o) => switch (o) {
  _ => print(o),
};
''',
    );
  }

  Future<void>
  test_constantPatternsWhoseBodiesAssignTheSwitchedVariable() async {
    await assertFlagsAndFixes(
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
      correctionContains: "'0 || 1 || 2'",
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
