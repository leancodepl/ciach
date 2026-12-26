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
}

@reflectiveTest
class AvoidEmptyStringFallbackTest() extends _ChainEndTest {
  @override
  void setUp() {
    rule = AvoidEmptyStringFallback();
    super.setUp();
  }

  Future<void> test_eachMember() async {
    await assertFixes(
      '''
bool f(String? s) => /*[0*/(s ?? '').isEmpty/*0]*/;
bool g(String? s) => /*[1*/(s ?? "").isNotEmpty/*1]*/;
int h(String? s) => /*[2*/(s ?? '').length/*2]*/;
''',
      fixed: '''
bool f(String? s) => s?.isEmpty ?? true;
bool g(String? s) => s?.isNotEmpty ?? false;
int h(String? s) => s?.length ?? 0;
''',
    );
  }

  Future<void> test_messageShowsTheReplacement() async {
    await assertDiagnosticsInRanges(
      '''
bool f(String? s) => [!(s ?? '').isEmpty!];
''',
      correctionContains: ["'s?.isEmpty ?? true'"],
    );
  }

  Future<void> test_codeAroundThatBindsTighterKeepsParentheses() async {
    await assertFixes(
      '''
bool f(String? s) => !/*[0*/(s ?? '').isEmpty/*0]*/;
int g(String? s) => /*[1*/(s ?? '').length/*1]*/ + 1;
bool h(String? s, bool b) => /*[2*/(s ?? '').isNotEmpty/*2]*/ && b;
bool i(String? s) => /*[3*/(s ?? '').length/*3]*/.isEven;
''',
      fixed: '''
bool f(String? s) => !(s?.isEmpty ?? true);
int g(String? s) => (s?.length ?? 0) + 1;
bool h(String? s, bool b) => (s?.isNotEmpty ?? false) && b;
bool i(String? s) => (s?.length ?? 0).isEven;
''',
    );
  }

  Future<void> test_lowPrecedenceValueGetsParentheses() async {
    await assertFixes(
      '''
bool f(String? a, String? b) => [!(a ?? b ?? '').isEmpty!];
''',
      fixed: '''
bool f(String? a, String? b) => (a ?? b)?.isEmpty ?? true;
''',
    );
  }

  Future<void> test_propertyChainValue() async {
    await assertFixes(
      '''
class A {
  String? name;
}
void f(A a) {
  print([!(a.name ?? '').length!]);
}
''',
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
    await assertFixes(
      '''
bool f(List<int>? xs) => /*[0*/(xs ?? [])/*0]*/.isEmpty;
bool g(List<int>? xs) => /*[1*/(xs ?? const <int>[])/*1]*/.isNotEmpty;
int h(Set<int>? xs) => /*[2*/(xs ?? {})/*2]*/.length;
int i(Map<String, int>? m) => /*[3*/(m ?? const {})/*3]*/.length;
''',
      fixed: '''
bool f(List<int>? xs) => xs?.isEmpty ?? true;
bool g(List<int>? xs) => xs?.isNotEmpty ?? false;
int h(Set<int>? xs) => xs?.length ?? 0;
int i(Map<String, int>? m) => m?.length ?? 0;
''',
    );
  }

  Future<void> test_lengthAssignmentIsNotFixed() async {
    await assertFixes('''
void f(List<int?>? xs) {
  [!(xs ?? [])!].length = 2;
}
''', fixed: null);
  }
}
