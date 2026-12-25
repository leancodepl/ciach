/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:ciach_lints/src/avoid_empty_collection_fallback.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(AvoidEmptyCollectionFallbackTest);
  });
}

@reflectiveTest
class AvoidEmptyCollectionFallbackTest() extends FixTest {
  @override
  void setUp() {
    rule = AvoidEmptyCollectionFallback();
    super.setUp();
  }

  @override
  FixProducer get fix => SkipNullCollection.new;

  Future<void> test_loopOverParameter() async {
    await assertFlagsAndFixes(
      '''
void f(List<int>? xs) {
  for (final x in xs ?? const []) {
    print(x);
  }
}
''',
      'xs ?? const []',
      correctionContains: "'if (xs != null)' around the loop",
      fixed: '''
void f(List<int>? xs) {
  if (xs != null) {
    for (final x in xs) {
      print(x);
    }
  }
}
''',
    );
  }

  Future<void> test_loopOverProperty() async {
    await assertFlagsAndFixes(
      '''
class A {
  List<int>? items;
}

void f(A a) {
  for (final x in a.items ?? <int>[]) print(x);
}
''',
      'a.items ?? <int>[]',
      correctionContains: "'if (a.items case final items?)' around the loop",
      fixed: '''
class A {
  List<int>? items;
}

void f(A a) {
  if (a.items case final items?) {
    for (final x in items) print(x);
  }
}
''',
    );
  }

  Future<void> test_loopOverPrivatePropertyBindsItWithoutUnderscores() async {
    await assertFlagsAndFixes(
      '''
class A {
  List<int>? _items;
}

void f(A a) {
  for (final x in a._items ?? <int>[]) print(x);
}
''',
      'a._items ?? <int>[]',
      correctionContains: "'if (a._items case final items?)' around the loop",
      fixed: '''
class A {
  List<int>? _items;
}

void f(A a) {
  if (a._items case final items?) {
    for (final x in items) print(x);
  }
}
''',
    );
  }

  Future<void> test_loopWithPattern() async {
    await assertFlagsAndFixes(
      '''
void f(List<(int, int)>? pairs) {
  for (final (a, b) in pairs ?? const <(int, int)>[]) {
    print(a + b);
  }
}
''',
      'pairs ?? const <(int, int)>[]',
      correctionContains: "'if (pairs != null)' around the loop",
      fixed: '''
void f(List<(int, int)>? pairs) {
  if (pairs != null) {
    for (final (a, b) in pairs) {
      print(a + b);
    }
  }
}
''',
    );
  }

  Future<void> test_loopKeepsMultilineStrings() async {
    await assertFlagsAndFixes(
      r"""
void f(List<int>? xs) {
  for (final x in xs ?? const []) {
    print('''
$x''');
  }
}
""",
      'xs ?? const []',
      correctionContains: "'if (xs != null)' around the loop",
      fixed: r"""
void f(List<int>? xs) {
  if (xs != null) {
    for (final x in xs) {
      print('''
$x''');
    }
  }
}
""",
    );
  }

  Future<void> test_loopElement() async {
    await assertFlagsAndFixes(
      '''
List<int> f(List<int>? xs) => [for (final x in xs ?? const <int>[]) x + 1];
''',
      'xs ?? const <int>[]',
      correctionContains: "'if (xs != null)' around the loop",
      fixed: '''
List<int> f(List<int>? xs) => [if (xs != null) for (final x in xs) x + 1];
''',
    );
  }

  Future<void> test_parenthesized() async {
    await assertFlagsAndFixes(
      '''
void f(Set<int>? xs) {
  for (final x in (xs ?? {})) {
    print(x);
  }
}
''',
      '(xs ?? {})',
      correctionContains: "'if (xs != null)' around the loop",
      fixed: '''
void f(Set<int>? xs) {
  if (xs != null) {
    for (final x in xs) {
      print(x);
    }
  }
}
''',
    );
  }

  Future<void> test_spread() async {
    await assertFlagsAndFixes(
      '''
List<int> f(List<int>? xs) => [0, ...(xs ?? [])];
''',
      '(xs ?? [])',
      correctionContains: "'...?xs'",
      fixed: '''
List<int> f(List<int>? xs) => [0, ...?xs];
''',
    );
  }

  Future<void> test_spreadOfMap() async {
    await assertFlagsAndFixes(
      '''
Map<String, int> f(Map<String, int>? m) => {...(m ?? const {})};
''',
      '(m ?? const {})',
      correctionContains: "'...?m'",
      fixed: '''
Map<String, int> f(Map<String, int>? m) => {...?m};
''',
    );
  }

  Future<void> test_callTargetHasNoFix() async {
    await assertFlagsAndFixes(
      '''
Iterable<int> f(List<int>? xs) => (xs ?? const []).map((x) => x + 1);
''',
      '(xs ?? const [])',
      correctionContains: "a null-aware call on 'xs'",
      fixed: null,
    );
  }

  Future<void> test_propertyTargetHasNoFix() async {
    await assertFlagsAndFixes(
      '''
int f(List<int>? xs) => (xs ?? const []).length;
''',
      '(xs ?? const [])',
      correctionContains: "a null-aware call on 'xs'",
      fixed: null,
    );
  }

  Future<void> test_loopThatReadsTheNameHasNoFix() async {
    await assertFlagsAndFixes(
      '''
class A {
  List<int>? items;
}

void f(A a, List<int> items) {
  for (final x in a.items ?? const <int>[]) {
    items.add(x);
  }
}
''',
      'a.items ?? const <int>[]',
      correctionContains: "'if (a.items case final items?)' around the loop",
      fixed: null,
    );
  }

  Future<void> test_loopOverFieldNamedOnlyWithUnderscoresHasNoFix() async {
    await assertFlagsAndFixes(
      '''
class A {
  List<int>? __;

  void f() {
    for (final x in __ ?? const <int>[]) print(x);
  }
}
''',
      '__ ?? const <int>[]',
      correctionContains: "'if (… case final name?)' around the loop",
      fixed: null,
    );
  }

  Future<void> test_loopThatReadsTheFieldHasNoFix() async {
    // A call in the loop can change `items`, which the bound `items` would
    // hide.
    await assertFlagsAndFixes(
      '''
class A {
  List<int>? items;

  void clear() => items = null;

  void f() {
    for (final x in items ?? const <int>[]) {
      clear();
      print(items?.length ?? x);
    }
  }
}
''',
      'items ?? const <int>[]',
      correctionContains: "'if (items case final items?)' around the loop",
      fixed: null,
    );
  }

  Future<void> test_loopThatAssignsTheParameter() async {
    await assertFlagsAndFixes(
      '''
void f(List<int>? xs) {
  for (final x in xs ?? const []) {
    xs = null;
    print(x);
  }
}
''',
      'xs ?? const []',
      correctionContains: "'if (xs != null)' around the loop",
      fixed: '''
void f(List<int>? xs) {
  if (xs != null) {
    for (final x in xs) {
      xs = null;
      print(x);
    }
  }
}
''',
    );
  }

  Future<void> test_labeledLoopHasNoFix() async {
    await assertFlagsAndFixes(
      '''
void f(List<int>? xs) {
  outer:
  for (final x in xs ?? const []) {
    if (x > 0) continue outer;
  }
}
''',
      'xs ?? const []',
      correctionContains: "'if (xs != null)' around the loop",
      fixed: null,
    );
  }

  Future<void> test_unnamedIterableHasNoFix() async {
    await assertFlagsAndFixes(
      '''
void f(List<List<int>?> xss) {
  for (final x in xss[0] ?? const []) {
    print(x);
  }
}
''',
      'xss[0] ?? const []',
      correctionContains: "an 'if (… case final name?)' around the loop",
      fixed: null,
    );
  }

  Future<void> test_storedFallback() async {
    await assertNoDiagnostics('''
List<int> f(List<int>? xs) {
  final ys = xs ?? const [];
  return ys;
}
''');
  }

  Future<void> test_nonEmptyFallback() async {
    await assertNoDiagnostics('''
void f(List<int>? xs) {
  for (final x in xs ?? const [1]) {
    print(x);
  }
}
''');
  }

  Future<void> test_nullAwareSpread() async {
    await assertNoDiagnostics('''
List<int> f(List<int>? xs) => [...?xs];
''');
  }
}
