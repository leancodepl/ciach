/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:checks/checks.dart';
import 'package:ciach_lints/src/unnecessary_type_argument.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(UnnecessaryTypeArgumentTest);
  });
}

/// Generic functions, named after what they return for a type argument `T`.
const _prelude = '''
import 'dart:async';

T value<T>([Object? x]) => throw 0;
T? nullable<T>([Object? x]) => throw 0;
List<T> list<T>([Object? x]) => throw 0;
FutureOr<T> futureOr<T>([Object? x]) => throw 0;
Map<K, List<V>> map<K, V>([Object? x]) => throw 0;
T valueOf<T>(T x) => x;
List<T> listOf<T>(T x) => [x];
int length<T>(T x) => 1;
K first<K, V>(K x, V y) => x;
List<K> keys<K, V>(Map<K, V> x) => [...x.keys];

class Box<T> {
  const Box(this.value);
  Box.twice(this.value);
  final T value;
}

extension Lists on int {
  List<T> times<T>(T x) => .filled(this, x);
}

''';

@reflectiveTest
class UnnecessaryTypeArgumentTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = UnnecessaryTypeArgument();
    super.setUp();
  }

  /// Checks that each key of [rewrites] gets a diagnostic on the type
  /// arguments that its value lacks, and that the fix turns it into the
  /// value, which compiles with no diagnostics and gives every expression the
  /// type that it had.
  Future<void> assertRewrites(Map<String, String> rewrites) async {
    final source = '$_prelude${rewrites.keys.join('\n')}\n';
    final fixed = '$_prelude${rewrites.values.join('\n')}\n';
    await assertDiagnostics(source, [
      for (final (:start, :end) in _removedTypeArguments(source, fixed))
        lint(start, end - start),
    ]);
    final types = _typesIn(await _resolve(source));
    check(
      await applyFixes(
        source,
        UnnecessaryTypeArgument.code,
        RemoveTypeArgument.new,
      ),
    ).equals(fixed);
    final result = await _resolve(fixed);
    check(result.diagnostics).isEmpty;
    check(_typesIn(result)).deepEquals(types);
  }

  Future<ResolvedUnitResult> _resolve(String code) =>
      resolveFile(newFile('$testPackageLibPath/resolved.dart', code).path);

  Future<void> test_calls() async {
    await assertRewrites({
      'num a() => value<num>();': 'num a() => value();',
      'num? b() => value<num?>();': 'num? b() => value();',
      'num? c() => nullable<num>();': 'num? c() => nullable();',
      'List<num> d() => list<num>();': 'List<num> d() => list();',
      'List<num>? e() => list<num>();': 'List<num>? e() => list();',
      'FutureOr<num> f() => futureOr<num>();':
          'FutureOr<num> f() => futureOr();',
      'Map<int, List<num>> g() => map<int, num>();':
          'Map<int, List<num>> g() => map();',
      'List<num>? h(int? n) => n?.times<num>(1);':
          'List<num>? h(int? n) => n?.times(1);',
      'num i(T Function<T>(T) call) => call<num>(1);':
          'num i(T Function<T>(T) call) => call(1);',
    });
  }

  Future<void> test_constructorCalls() async {
    await assertRewrites({
      'Box<num> a() => Box<num>(1);': 'Box<num> a() => Box(1);',
      'Box<num>? b() => Box<num>(1);': 'Box<num>? b() => Box(1);',
      'Box<num?> c() => Box<num?>(1);': 'Box<num?> c() => Box(1);',
      'Box<num> d() => Box<num>.twice(1);': 'Box<num> d() => Box.twice(1);',
      'const Box<num> e = Box<num>(1);': 'const Box<num> e = Box(1);',
      'Box<Box<num>> f() => Box<Box<num>>(Box<num>(1));':
          'Box<Box<num>> f() => Box(Box(1));',
    });
  }

  Future<void> test_otherUsesOfAClassNameAreNotFlagged() async {
    await assertNoDiagnostics('''
${_prelude}Box<num> Function(num) a() => Box<num>.new;
Type b() => Box<num>;
Object c() => Box<num>(1);
''');
  }

  Future<void> test_collectionLiterals() async {
    await assertRewrites({
      'List<num> a() => <num>[1];': 'List<num> a() => [1];',
      'List<num>? b() => <num>[1];': 'List<num>? b() => [1];',
      'Set<num> c() => <num>{};': 'Set<num> c() => {};',
      'Set<num> d(Set<int> x) => <num>{...x};':
          'Set<num> d(Set<int> x) => {...x};',
      'Map<int, num> e() => <int, num>{1: 1};': 'Map<int, num> e() => {1: 1};',
      'const List<num> f = <num>[1];': 'const List<num> f = [1];',
      'List<dynamic> g() => <dynamic>[1];': 'List<dynamic> g() => [1];',
    });
  }

  Future<void> test_argumentOfACallThatLosesItsTypeArgument() async {
    await assertRewrites({
      'List<List<num>> a() => listOf<List<num>>(<num>[1]);':
          'List<List<num>> a() => listOf([1]);',
    });
  }

  Future<void> test_messageNamesAllTypeArguments() async {
    const source = 'Map<int, num> a() => <int, num>{};\n';
    await assertDiagnostics(source, [
      lint(
        source.lastIndexOf('<'),
        '<int, num>'.length,
        messageContainsAll: ["'<int, num>'"],
        correctionContains: "'<int, num>'",
      ),
    ]);
  }

  /// Without the type argument, each of these calls would infer another one:
  /// `num?` for the first two, `num` for the third, and `int` for the last.
  Future<void> test_typeArgumentThatTheContextChangesIsNotFlagged() async {
    await assertNoDiagnostics('''
${_prelude}num? a() => value<num>();
num? b() => valueOf<num>(1);
num? c() => nullable<num?>();
dynamic d() => valueOf<dynamic>(1);
''');
  }

  Future<void> test_typeArgumentThatIsNotInTheReturnTypeIsNotFlagged() async {
    await assertNoDiagnostics('''
${_prelude}int a() => length<num>(1);
List<int> b() => keys<int, num>({1: 1});
int c() => first<int, num>(1, 1);
''');
  }

  Future<void> test_otherContextTypeIsNotFlagged() async {
    await assertNoDiagnostics('''
${_prelude}Iterable<num> a() => <num>[1];
Object b() => listOf<num>(1);
Future<List<num>> c() async => <num>[1];
''');
  }

  Future<void> test_typeArgumentWithoutContextTypeIsNotFlagged() async {
    await assertNoDiagnostics('''
${_prelude}final a = <num>[1];
final b = listOf<num>(1);
final c = listOf(<num>[1]);
''');
  }

  Future<void> test_whereTypeAndCastOfTheSdkAreNotFlagged() async {
    await assertNoDiagnostics('''
Iterable<int> a(List<num> list) => list.whereType<int>();
List<int> b(List<num> list) => list.cast<int>();
''');
  }

  Future<void> test_castOfAnotherLibraryIsFlagged() async {
    await assertRewrites({
      'List<T> cast<T>() => [];': 'List<T> cast<T>() => [];',
      'List<num> a() => cast<num>();': 'List<num> a() => cast();',
    });
  }
}

/// The ranges of the type argument lists in [source] that [fixed], which is
/// [source] without some of them, lacks.
List<({int start, int end})> _removedTypeArguments(
  String source,
  String fixed,
) {
  final removed = <({int start, int end})>[];
  var start = 0;
  for (var i = 0; i < fixed.length; i++, start++) {
    if (source[start] != fixed[i]) {
      var end = start;
      var depth = 0;
      do {
        depth += switch (source[end++]) {
          '<' => 1,
          '>' => -1,
          _ => 0,
        };
      } while (depth > 0);
      removed.add((start: start, end: end));
      start = end;
    }
  }
  return removed;
}

/// The types of the expressions in [result], and the type arguments of the
/// calls.
List<String> _typesIn(ResolvedUnitResult result) {
  final types = _Types();
  result.unit.accept(types);
  return types.types;
}

class _Types() extends GeneralizingAstVisitor<void> {
  final types = <String>[];

  @override
  void visitExpression(Expression node) {
    super.visitExpression(node);
    types.add('${node.staticType}');
    if (node is InvocationExpression) {
      types.add('${node.typeArgumentTypes}');
    }
  }
}
