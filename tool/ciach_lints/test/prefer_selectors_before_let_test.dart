/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:checks/checks.dart';
import 'package:ciach_lints/src/prefer_selectors_before_let.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferSelectorsBeforeLetTest);
  });
}

const _import = "import 'package:ciach/src/util/extensions.dart';\n\n";

@reflectiveTest
class PreferSelectorsBeforeLetTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = PreferSelectorsBeforeLet();
    super.setUp();
    newPackage('ciach').addFile('lib/src/util/extensions.dart', '''
extension Let<T extends Object> on T {
  R let<R>(R Function(T it) transform) => transform(this);
}
''');
    writeTestPackageConfig2();
  }

  /// Checks that `$_import$code` gets one diagnostic per snippet in
  /// [flagged], each spanning the `let` call that starts with the snippet,
  /// and that [PreferSelectorsBeforeLet]'s fix turns it into
  /// `$_import$fixed`, which compiles with no diagnostics.
  Future<void> assertRewrites(
    String code,
    List<String> flagged, {
    required String fixed,
  }) async {
    final source = '$_import$code';
    final spans = <(int, int)>[];
    var from = 0;
    for (final snippet in flagged) {
      final start = source.indexOf(snippet, from);
      final end = _endOfCall(source, source.indexOf('.let(', start) + 4);
      spans.add((start, end - start));
      from = end;
    }
    await assertDiagnostics(source, [
      for (final (start, length) in spans) lint(start, length),
    ]);
    check(
      await applyFixes(
        source,
        PreferSelectorsBeforeLet.code,
        MoveSelectorsBeforeLet.new,
      ),
    ).equals('$_import$fixed');
    final file = newFile('$testPackageLibPath/fixed.dart', '$_import$fixed');
    check((await resolveFile(file.path)).diagnostics).isEmpty;
  }

  /// The offset after the parenthesis that closes the one at [open].
  static int _endOfCall(String source, int open) {
    var depth = 0;
    for (var i = open; i < source.length; i++) {
      switch (source[i]) {
        case '(':
          depth++;
        case ')':
          depth--;
          if (depth == 0) {
            return i + 1;
          }
      }
    }
    return -1;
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
    await assertDiagnostics(
      '''
${_import}int? f(String? s) => s?.let((v) => v.length + 1);
''',
      [
        lint(
          71,
          27,
          messageContainsAll: ["'.length'"],
          correctionContains: "'s?.length.let((length) => …)'",
        ),
      ],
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
${_import}int? f(String? s) => s?.let((v) => v.length + v.hashCode);
int? g(String? s) => s?.let((v) => v.length + v.length);
int? h(String? s) => s?.let(int.parse);
''');
  }

  Future<void> test_nullableGetterIsNotFlagged() async {
    await assertNoDiagnostics('''
${_import}class A {
  String? name;
}
String? f(A? a) => a?.let((v) => v.name ?? '');
''');
  }

  Future<void> test_selectorsAfterOtherCodeAreNotFlagged() async {
    await assertNoDiagnostics('''
${_import}int g() => 0;
int? f(String? s) => s?.let((v) => g() + v.length);
int? h(String? s, bool c) => s?.let((v) => c ? v.length : 0);
int? i(String? s, bool c) => s?.let((v) => c && v.isEmpty ? 1 : 0);
int? j(String? s, List<int> xs) => s?.let((v) => xs.indexOf(v.length));
''');
  }

  Future<void> test_writtenMemberIsNotFlagged() async {
    await assertNoDiagnostics('''
${_import}class A {
  int count = 0;
}
int? f(A? a) => a?.let((v) => v.count++);
int? g(A? a) => a?.let((v) => v.count = 1);
''');
  }

  Future<void> test_genericMethodWithInferredTypeIsNotFlagged() async {
    await assertNoDiagnostics('''
${_import}class A {
  T pick<T>(T value) => value;
}
int twice(int n) => n * 2;
int? f(A? a) => a?.let((v) => twice(v.pick(1)));
''');
  }

  Future<void> test_letOfAnotherExtensionIsNotFlagged() async {
    await assertNoDiagnostics('''
extension Let<T extends Object> on T {
  R let<R>(R Function(T it) transform) => transform(this);
}
int? f(String? s) => s?.let((v) => v.length + 1);
''');
  }

  Future<void> test_letWithTypeArgumentIsNotFlagged() async {
    await assertNoDiagnostics('''
${_import}num? f(String? s) => s?.let<num>((v) => v.length + 1);
''');
  }
}
