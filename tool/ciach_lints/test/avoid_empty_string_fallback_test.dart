/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:ciach_lints/src/avoid_empty_collection_fallback.dart';
import 'package:ciach_lints/src/avoid_empty_string_fallback.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';
import 'support/flags.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AvoidEmptyStringFallbackTest);
    defineReflectiveTests(EmptyCollectionFallbackReadTest);
  });
}

/// Tests of [MoveFallbackToChainEnd], which fixes two rules.
abstract class _ChainEndTest() extends FixTest {
  @override
  FixProducer get fix => MoveFallbackToChainEnd.new;

  /// Checks that each snippet of [flagged] is flagged in [code], and that the
  /// fix turns [code] into [fixed].
  Future<void> assertRewrites(
    String code,
    List<String> flagged, {
    required String fixed,
  }) async {
    await assertFlagsAll(code, flagged);
    await assertFix(code, fixed);
  }
}

@reflectiveTest
class AvoidEmptyStringFallbackTest() extends _ChainEndTest {
  @override
  void setUp() {
    rule = AvoidEmptyStringFallback();
    super.setUp();
  }

  Future<void> test_eachMember() async {
    await assertRewrites(
      '''
bool f(String? s) => (s ?? '').isEmpty;
bool g(String? s) => (s ?? "").isNotEmpty;
int h(String? s) => (s ?? '').length;
''',
      ["(s ?? '').isEmpty", '(s ?? "").isNotEmpty', "(s ?? '').length"],
      fixed: '''
bool f(String? s) => s?.isEmpty ?? true;
bool g(String? s) => s?.isNotEmpty ?? false;
int h(String? s) => s?.length ?? 0;
''',
    );
  }

  Future<void> test_messageShowsTheReplacement() async {
    await assertFlags(
      '''
bool f(String? s) => (s ?? '').isEmpty;
''',
      "(s ?? '').isEmpty",
      correctionContains: "'s?.isEmpty ?? true'",
    );
  }

  Future<void> test_codeAroundThatBindsTighterKeepsParentheses() async {
    await assertRewrites(
      '''
bool f(String? s) => !(s ?? '').isEmpty;
int g(String? s) => (s ?? '').length + 1;
bool h(String? s, bool b) => (s ?? '').isNotEmpty && b;
bool i(String? s) => (s ?? '').length.isEven;
''',
      [
        "(s ?? '').isEmpty",
        "(s ?? '').length",
        "(s ?? '').isNotEmpty",
        "(s ?? '').length",
      ],
      fixed: '''
bool f(String? s) => !(s?.isEmpty ?? true);
int g(String? s) => (s?.length ?? 0) + 1;
bool h(String? s, bool b) => (s?.isNotEmpty ?? false) && b;
bool i(String? s) => (s?.length ?? 0).isEven;
''',
    );
  }

  Future<void> test_lowPrecedenceValueGetsParentheses() async {
    await assertRewrites(
      '''
bool f(String? a, String? b) => (a ?? b ?? '').isEmpty;
''',
      ["(a ?? b ?? '').isEmpty"],
      fixed: '''
bool f(String? a, String? b) => (a ?? b)?.isEmpty ?? true;
''',
    );
  }

  Future<void> test_propertyChainValue() async {
    await assertRewrites(
      '''
class A {
  String? name;
}
void f(A a) {
  print((a.name ?? '').length);
}
''',
      ["(a.name ?? '').length"],
      fixed: '''
class A {
  String? name;
}
void f(A a) {
  print(a.name?.length ?? 0);
}
''',
    );
  }

  Future<void> test_nonEmptyFallbackIsNotFlagged() async {
    await assertNoDiagnostics('''
bool f(String? s) => (s ?? 'a').isEmpty;
''');
  }

  Future<void> test_otherMemberIsNotFlagged() async {
    await assertNoDiagnostics('''
String f(String? s) => (s ?? '').toString();
int g(String? s) => (s ?? '').hashCode;
''');
  }

  Future<void> test_extensionGetterIsNotFlagged() async {
    await assertNoDiagnostics('''
extension on Object {
  bool get isBlank => false;
}
bool f(String? s) => (s ?? '').isBlank;
''');
  }

  Future<void> test_cascadeIsNotFlagged() async {
    await assertNoDiagnostics('''
String f(String? s) => (s ?? '')..isEmpty;
''');
  }

  Future<void> test_emptyCollectionIsLeftToTheCollectionRule() async {
    await assertNoDiagnostics('''
bool f(List<int>? xs) => (xs ?? const []).isEmpty;
''');
  }
}

/// [MoveFallbackToChainEnd] on the reads that `avoid_empty_collection_fallback`
/// reports.
@reflectiveTest
class EmptyCollectionFallbackReadTest() extends _ChainEndTest {
  @override
  void setUp() {
    rule = AvoidEmptyCollectionFallback();
    super.setUp();
  }

  Future<void> test_eachEmptyCollection() async {
    await assertRewrites(
      '''
bool f(List<int>? xs) => (xs ?? []).isEmpty;
bool g(List<int>? xs) => (xs ?? const <int>[]).isNotEmpty;
int h(Set<int>? xs) => (xs ?? {}).length;
int i(Map<String, int>? m) => (m ?? const {}).length;
''',
      ['(xs ?? [])', '(xs ?? const <int>[])', '(xs ?? {})', '(m ?? const {})'],
      fixed: '''
bool f(List<int>? xs) => xs?.isEmpty ?? true;
bool g(List<int>? xs) => xs?.isNotEmpty ?? false;
int h(Set<int>? xs) => xs?.length ?? 0;
int i(Map<String, int>? m) => m?.length ?? 0;
''',
    );
  }

  Future<void> test_lengthAssignmentIsNotFixed() async {
    await assertFix('''
void f(List<int?>? xs) {
  (xs ?? []).length = 2;
}
''', null);
  }
}
