// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer/src/diagnostic/diagnostic.dart' as diag;
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:ciach_lints/src/prefer_let.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';
import 'support/flags.dart';
import 'support/let.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferLetTest);
    defineReflectiveTests(PreferLetWithoutExtensionTest);
  });
}

@reflectiveTest
class PreferLetTest() extends FixTest {
  @override
  void setUp() {
    rule = PreferLet();
    super.setUp();
    addLetPackage();
  }

  @override
  FixProducer get fix => ReplaceWithLet.new;

  /// Checks that the ranges that are marked in [content] are flagged with
  /// [sketches], when given, as the suggestions, and that the fix turns the
  /// code into [fixed].
  Future<void> assertRewrites(
    String content, {
    List<String> sketches = const [],
    required String fixed,
  }) => assertFixes(
    content,
    correctionContains: [for (final sketch in sketches) "'$sketch'"],
    fixed: fixed,
  );

  Future<void> test_switchToChain() async {
    await assertRewrites(
      '''
class Box {
  Box? inner;
  int size = 0;
}
int? f(Box? b) => /*[0*/switch (b) {
  final v? => v.inner!.size,
  null => null,
}/*0]*/;
List<int>? g(List<List<int>>? l) => /*[1*/switch (l) {
  final v? => v[0],
  null => null,
}/*1]*/;
Box? h(Box? b) => /*[2*/switch (b) {
  final v? => v,
  null => null,
}/*2]*/;
''',
      sketches: ['b?.inner!.size', 'l?[0]', 'b'],
      fixed: '''
class Box {
  Box? inner;
  int size = 0;
}
int? f(Box? b) => b?.inner!.size;
List<int>? g(List<List<int>>? l) => l?[0];
Box? h(Box? b) => b;
''',
    );
  }

  Future<void> test_switchToTearOff() async {
    await assertRewrites(
      '''
int? f(String? s) => [!switch (s) {
  final v? => int.parse(v),
  null => null,
}!];
''',
      sketches: ['s?.let(int.parse)'],
      fixed:
          '''
${letImport}int? f(String? s) => s?.let(int.parse);
''',
    );
  }

  Future<void> test_switchToLambda() async {
    await assertRewrites(
      '''
int? f(String? s) => [!switch (s) {
  final v? => v.length + 1,
  null => null,
}!];
''',
      sketches: ['s?.let((v) => …)'],
      fixed:
          '''
${letImport}int? f(String? s) => s?.let((v) => v.length + 1);
''',
    );
  }

  Future<void> test_nullArmFirst() async {
    await assertRewrites(
      '''
int? f(String? s) => [!switch (s) {
  null => null,
  final v => int.parse(v, radix: 16),
}!];
''',
      fixed:
          '''
${letImport}int? f(String? s) => s?.let((v) => int.parse(v, radix: 16));
''',
    );
  }

  Future<void> test_wildcardArmLast() async {
    await assertRewrites(
      '''
int? f(String? s) => [!switch (s) {
  final v? => v.length + 2,
  _ => null,
}!];
''',
      fixed:
          '''
${letImport}int? f(String? s) => s?.let((v) => v.length + 2);
''',
    );
  }

  Future<void> test_typedVariable() async {
    await assertRewrites(
      '''
int? f(String? s) => /*[0*/switch (s) {
  final String v? => v.length + 1,
  null => null,
}/*0]*/;
int? g(String? s) => /*[1*/switch (s) {
  final String v => v.length + 1,
  _ => null,
}/*1]*/;
''',
      fixed:
          '''
${letImport}int? f(String? s) => s?.let((String v) => v.length + 1);
int? g(String? s) => s?.let((String v) => v.length + 1);
''',
    );
  }

  Future<void> test_lowPrecedenceTarget() async {
    await assertRewrites(
      '''
int? f(String? a, String? b) => [!switch (a ?? b) {
  final v? => v.length + 1,
  null => null,
}!];
''',
      fixed:
          '''
${letImport}int? f(String? a, String? b) => (a ?? b)?.let((v) => v.length + 1);
''',
    );
  }

  Future<void> test_existingImport() async {
    await assertRewrites(
      '''
${letImport}int g(String s) => s.let((v) => v.length + 1);

int? f(String? s) => [!switch (s) {
  final v? => v.length + 1,
  null => null,
}!];
''',
      fixed:
          '''
${letImport}int g(String s) => s.let((v) => v.length + 1);

int? f(String? s) => s?.let((v) => v.length + 1);
''',
    );
  }

  Future<void> test_conditional() async {
    await assertRewrites(
      '''
int? f(String? s) => /*[0*/s == null ? null : s.length/*0]*/;
int? g(String? s) => /*[1*/s != null ? int.parse(s) : null/*1]*/;
int h(String? s) => /*[2*/s == null ? 0 : s.length + 1/*2]*/;
int i(String? s) => /*[3*/null != s ? s.length : s.hashCode/*3]*/;
''',
      sketches: [
        's?.length',
        's?.let(int.parse)',
        's?.let((s) => …) ?? …',
        's?.length ?? …',
      ],
      fixed:
          '''
${letImport}int? f(String? s) => s?.length;
int? g(String? s) => s?.let(int.parse);
int h(String? s) => s?.let((s) => s.length + 1) ?? 0;
int i(String? s) => s?.length ?? s.hashCode;
''',
    );
  }

  Future<void> test_conditionalFallbackNeedsParentheses() async {
    await assertRewrites(
      '''
int f(String? s, bool b) => [!s == null ? (b ? 1 : 2) : s.length!];
''',
      fixed: '''
int f(String? s, bool b) => s?.length ?? (b ? 1 : 2);
''',
    );
  }

  Future<void> test_conditionalNotUsingTheVariable() async {
    await assertNoDiagnostics('''
int f(String? s, String t) => s == null ? 0 : t.length;
bool g(String? s) => s == null ? false : true;
''');
  }

  Future<void> test_conditionalOnField() async {
    await assertRewrites(
      '''
class C {
  String? s;
  int? f() => /*[0*/s == null ? null : s!.length/*0]*/;
  int g() => /*[1*/s != null ? int.parse(s!) : 0/*1]*/;
}
int h(C c) => /*[2*/c.s != null ? c.s!.length + 1 : -1/*2]*/;
int i(C c, int s) => /*[3*/c.s == null ? 0 : c.s!.length + s/*3]*/;
''',
      sketches: [
        's?.length',
        's?.let(int.parse) ?? …',
        'c.s?.let((s) => …) ?? …',
        'c.s?.let((it) => …) ?? …',
      ],
      fixed:
          '''
${letImport}class C {
  String? s;
  int? f() => s?.length;
  int g() => s?.let(int.parse) ?? 0;
}
int h(C c) => c.s?.let((s) => s.length + 1) ?? -1;
int i(C c, int s) => c.s?.let((it) => it.length + s) ?? 0;
''',
    );
  }

  Future<void> test_conditionalOnPrivateField() async {
    await assertRewrites(
      '''
class C {
  String? _s;
  int f() => /*[0*/_s == null ? 0 : _s!.length + 1/*0]*/;
}
int g(C c) => /*[1*/c._s != null ? c._s!.length + 1 : -1/*1]*/;
''',
      sketches: ['_s?.let((s) => …) ?? …', 'c._s?.let((s) => …) ?? …'],
      fixed:
          '''
${letImport}class C {
  String? _s;
  int f() => _s?.let((s) => s.length + 1) ?? 0;
}
int g(C c) => c._s?.let((s) => s.length + 1) ?? -1;
''',
    );
  }

  Future<void> test_conditionalOnFieldNamedOnlyWithUnderscores() async {
    await assertRewrites(
      '''
class C {
  String? __;
}
int f(C c) => [!c.__ != null ? c.__!.length + 1 : -1!];
''',
      sketches: ['c.__?.let((it) => …) ?? …'],
      fixed:
          '''
${letImport}class C {
  String? __;
}
int f(C c) => c.__?.let((it) => it.length + 1) ?? -1;
''',
    );
  }

  Future<void> test_conditionalOnPrivateFieldClashingWithAParameter() async {
    await assertRewrites(
      '''
class C {
  String? _s;
}
int f(C c, int s) => [!c._s == null ? 0 : c._s!.length + s!];
''',
      sketches: ['c._s?.let((it) => …) ?? …'],
      fixed:
          '''
${letImport}class C {
  String? _s;
}
int f(C c, int s) => c._s?.let((it) => it.length + s) ?? 0;
''',
    );
  }

  Future<void> test_conditionalOnFieldUsedBare() async {
    await assertRewrites(
      '''
class C {
  String? s;
  int f() => /*[0*/s == null ? 0 : s.hashCode/*0]*/;
  String? g() => /*[1*/s != null ? s : null/*1]*/;
  int h() => /*[2*/s != null ? s!.length + s.hashCode : 0/*2]*/;
}
''',
      sketches: ['s?.hashCode ?? …', 's', 's?.let((s) => …) ?? …'],
      fixed:
          '''
${letImport}class C {
  String? s;
  int f() => s?.hashCode ?? 0;
  String? g() => s;
  int h() => s?.let((s) => s.length + s.hashCode) ?? 0;
}
''',
    );
  }

  Future<void> test_conditionalAssigningTheField() async {
    await assertNoDiagnostics('''
class C {
  int? n;
  int f() => n == null ? 0 : n = n! + 1;
}
''');
  }

  Future<void> test_wildcardArmFirst() async {
    // The value arm is unreachable, which the analyzer reports on its own.
    await assertDiagnostics(
      '''
int? f(String? s) => switch (s) {
  _ => null,
  final v? => v.length,
};
''',
      [error(diag.deadCode, 49, 20), error(diag.unreachableSwitchCase, 58, 2)],
    );
  }

  Future<void> test_switchWithFallback() async {
    await assertRewrites(
      '''
int f(String? s) => /*[0*/switch (s) {
  final v? => v.length,
  null => 0,
}/*0]*/;
int g(String? s) => /*[1*/switch (s) {
  final v? => v.length + 1,
  _ => 0,
}/*1]*/;
''',
      sketches: ['s?.length ?? …', 's?.let((v) => …) ?? …'],
      fixed:
          '''
${letImport}int f(String? s) => s?.length ?? 0;
int g(String? s) => s?.let((v) => v.length + 1) ?? 0;
''',
    );
  }

  Future<void> test_guard() async {
    await assertNoDiagnostics('''
int? f(String? s) => switch (s) {
  final v? when v.isNotEmpty => v.length,
  _ => null,
};
''');
  }

  Future<void> test_threeArms() async {
    await assertNoDiagnostics('''
int? f(Object? o) => switch (o) {
  final String v? => v.length,
  final int v? => v,
  _ => null,
};
''');
  }

  Future<void> test_typePatternNarrows() async {
    await assertNoDiagnostics('''
int? f(Object? o) => switch (o) {
  final String v => v.length,
  _ => null,
};
''');
  }

  Future<void> test_switchStatement() async {
    await assertNoDiagnostics('''
int? f(String? s) {
  int? length;
  switch (s) {
    case final v?:
      length = v.length;
    case null:
      length = null;
  }
  return length;
}
''');
  }
}

/// A package that can't import ciach's `lib/src/util/extensions.dart`.
@reflectiveTest
class PreferLetWithoutExtensionTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = PreferLet();
    super.setUp();
  }

  Future<void> test_onlyTheNullAwareChainIsReported() async {
    await assertDiagnosticsInRanges(
      '''
int? f(String? s) => [!s == null ? null : s.length!];
int? g(String? s) => s != null ? int.parse(s) : null;
''',
      correctionContains: ["'s?.length'"],
    );
  }
}
