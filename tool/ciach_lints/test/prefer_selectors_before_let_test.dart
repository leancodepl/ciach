/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:ciach_lints/src/prefer_selectors_before_let.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';
import 'support/flags.dart';
import 'support/let.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferSelectorsBeforeLetTest);
  });
}

@reflectiveTest
class PreferSelectorsBeforeLetTest() extends FixTest {
  @override
  void setUp() {
    rule = PreferSelectorsBeforeLet();
    super.setUp();
    addLetPackage();
  }

  @override
  FixProducer get fix => MoveSelectorsBeforeLet.new;

  /// Checks that each statement of [code] that contains one of [flagged], the
  /// starts of `let` calls, is flagged from there to its `;`, and that the fix
  /// turns [code] into [fixed]. Both follow the import of `let`.
  Future<void> assertRewrites(
    String code,
    List<String> flagged, {
    required String fixed,
  }) async {
    var end = 0;
    final calls = [
      for (final start in flagged)
        code.substring(
          end = code.indexOf(start, end),
          end = code.indexOf(';', end),
        ),
    ];
    await assertFlagsAll('$letImport$code', calls);
    await assertFix('$letImport$code', '$letImport$fixed');
  }

  Future<void> test_callOfAFunctionBecomesATearOff() async {
    await assertRewrites(
      '''
int twice(int n) => n * 2;
int? f(String? s) => s?.let((v) => twice(v.length));
int? g(String? s) => s?.let((v) => int.parse(v.toString()));
''',
      ['s?.let', 's?.let'],
      fixed: '''
int twice(int n) => n * 2;
int? f(String? s) => s?.length.let(twice);
int? g(String? s) => s?.toString().let(int.parse);
''',
    );
  }

  Future<void> test_otherBodyGetsAParameterNamedAfterTheGetter() async {
    await assertRewrites(
      '''
int? f(String? s) => s?.let((v) => v.length + 1);
''',
      ['s?.let'],
      fixed: '''
int? f(String? s) => s?.length.let((length) => length + 1);
''',
    );
  }

  Future<void> test_bodyThatOnlyAppliesSelectorsBecomesAChain() async {
    await assertRewrites(
      '''
class A {
  A? next;
  int count = 0;
}
int? f(A? a) => a?.let((v) => v.count);
int? g(A? a) => a?.let((v) => v.next?.count);
int? h(A? a) => a?.let((v) => v.next!.count);
// Keeps the import used.
int? i(A? a) => a?.let((v) => v.count + v.count);
''',
      ['a?.let', 'a?.let', 'a?.let'],
      fixed: '''
class A {
  A? next;
  int count = 0;
}
int? f(A? a) => a?.count;
int? g(A? a) => a?.next?.count;
int? h(A? a) => a?.next!.count;
// Keeps the import used.
int? i(A? a) => a?.let((v) => v.count + v.count);
''',
    );
  }

  Future<void> test_chainOfGettersMovesUpToTheLastNonNullableValue() async {
    await assertRewrites(
      '''
class A {
  B b = B();
}
class B {
  C c = C();
  int? n;
}
class C {
  int n = 0;
}
int? f(A? a) => a?.let((v) => v.b.c.n + 1);
int? g(A? a) => a?.let((v) => (v.b.n ?? 0) + 1);
''',
      ['a?.let', 'a?.let'],
      fixed: '''
class A {
  B b = B();
}
class B {
  C c = C();
  int? n;
}
class C {
  int n = 0;
}
int? f(A? a) => a?.b.c.n.let((n) => n + 1);
int? g(A? a) => a?.b.let((b) => (b.n ?? 0) + 1);
''',
    );
  }

  Future<void> test_letWithoutQuestionMark() async {
    await assertRewrites(
      '''
int f(String s) => s.let((v) => v.length + 1);
''',
      ['s.let'],
      fixed: '''
int f(String s) => s.length.let((length) => length + 1);
''',
    );
  }

  Future<void> test_privateGetterNameLosesItsUnderscore() async {
    await assertRewrites(
      '''
class A {
  int _count = 0;
}
int? f(A? a) => a?.let((v) => v._count + 1);
''',
      ['a?.let'],
      fixed: '''
class A {
  int _count = 0;
}
int? f(A? a) => a?._count.let((count) => count + 1);
''',
    );
  }

  Future<void> test_messageShowsTheSelectorsAndTheReplacement() async {
    await assertFlags(
      '''
${letImport}int? f(String? s) => s?.let((v) => v.length + 1);
''',
      's?.let((v) => v.length + 1)',
      messageContainsAll: ["'.length'"],
      correctionContains: "'s?.length.let((length) => …)'",
    );
  }

  Future<void> test_interpolationFollowedByALetterKeepsItsBraces() async {
    await assertRewrites(
      r'''
String? f(String? s) => s?.let((v) => '${v.length}px');
''',
      ['s?.let'],
      fixed: r'''
String? f(String? s) => s?.length.let((length) => '${length}px');
''',
    );
  }

  Future<void> test_nameThatTheBodyUsesKeepsTheOldParameterName() async {
    await assertRewrites(
      '''
int? f(String? s, int length) => s?.let((v) => v.length + length);
''',
      ['s?.let'],
      fixed: '''
int? f(String? s, int length) => s?.length.let((v) => v + length);
''',
    );
  }

  Future<void> test_firstPartOfARecordInterpolationOrArgument() async {
    await assertRewrites(
      r'''
class Point {
  Point({required this.x, required this.y});
  final int x;
  final int y;
}
(int, int)? f(String? s) => s?.let((v) => (v.length + 1, 0));
String? g(String? s) => s?.let((v) => 'length ${v.length}, ${1}');
Point? h(String? s) => s?.let((v) => Point(x: v.length, y: 0));
''',
      ['s?.let', 's?.let', 's?.let'],
      fixed: r'''
class Point {
  Point({required this.x, required this.y});
  final int x;
  final int y;
}
(int, int)? f(String? s) => s?.length.let((length) => (length + 1, 0));
String? g(String? s) => s?.length.let((length) => 'length $length, ${1}');
Point? h(String? s) => s?.length.let((length) => Point(x: length, y: 0));
''',
    );
  }

  Future<void> test_parameterReadItselfIsNotFlagged() async {
    await assertNoDiagnostics('''
${letImport}int? f(String? s) => s?.let((v) => v.length + v.hashCode);
int? g(String? s) => s?.let((v) => v.length + v.length);
int? h(String? s) => s?.let(int.parse);
''');
  }

  Future<void> test_nullableGetterIsNotFlagged() async {
    await assertNoDiagnostics('''
${letImport}class A {
  String? name;
}
String? f(A? a) => a?.let((v) => v.name ?? '');
''');
  }

  Future<void> test_selectorsAfterOtherCodeAreNotFlagged() async {
    await assertNoDiagnostics('''
${letImport}int g() => 0;
int? f(String? s) => s?.let((v) => g() + v.length);
int? h(String? s, bool c) => s?.let((v) => c ? v.length : 0);
int? i(String? s, bool c) => s?.let((v) => c && v.isEmpty ? 1 : 0);
int? j(String? s, List<int> xs) => s?.let((v) => xs.indexOf(v.length));
''');
  }

  Future<void> test_writtenMemberIsNotFlagged() async {
    await assertNoDiagnostics('''
${letImport}class A {
  int count = 0;
}
int? f(A? a) => a?.let((v) => v.count++);
int? g(A? a) => a?.let((v) => v.count = 1);
''');
  }

  Future<void> test_genericMethodWithInferredTypeIsNotFlagged() async {
    await assertNoDiagnostics('''
${letImport}class A {
  T pick<T>(T value) => value;
}
int twice(int n) => n * 2;
int? f(A? a) => a?.let((v) => twice(v.pick(1)));
''');
  }

  Future<void> test_letOfAnotherExtensionIsNotFlagged() async {
    await assertNoDiagnostics('''
${letExtension}int? f(String? s) => s?.let((v) => v.length + 1);
''');
  }

  Future<void> test_letWithTypeArgumentIsNotFlagged() async {
    await assertNoDiagnostics('''
${letImport}num? f(String? s) => s?.let<num>((v) => v.length + 1);
''');
  }
}
