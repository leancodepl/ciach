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
import 'package:checks/checks.dart';
import 'package:ciach_lints/src/unnecessary_type_argument.dart';
import 'package:collection/collection.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';
import 'support/flags.dart';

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
class UnnecessaryTypeArgumentTest() extends FixTest {
  @override
  void setUp() {
    rule = UnnecessaryTypeArgument();
    super.setUp();
  }

  @override
  FixProducer get fix => RemoveTypeArgument.new;

  /// Checks that the type arguments between `«` and `»` in [declarations] are
  /// flagged, and that the fix removes them and gives every expression the
  /// type that it had. The declarations follow [_prelude].
  Future<void> assertRemoves(List<String> declarations) async {
    // The parts at odd indexes are the ones between `«` and `»`.
    final parts = '$_prelude${declarations.join('\n')}\n'.split(RegExp('[«»]'));
    final source = parts.join();
    await assertDiagnostics(source, [
      for (final (i, part) in parts.indexed)
        if (i.isOdd) lint(parts.take(i).join().length, part.length),
    ]);
    final types = _typesIn(result);
    final fixed = parts.whereIndexed((i, _) => i.isEven).join();
    await assertFix(source, fixed);
    check(_typesIn(await resolveWithoutDiagnostics(fixed))).deepEquals(types);
  }

  Future<void> test_calls() async {
    await assertRemoves([
      'num a() => value«<num>»();',
      'num? b() => value«<num?>»();',
      'num? c() => nullable«<num>»();',
      'List<num> d() => list«<num>»();',
      'List<num>? e() => list«<num>»();',
      'FutureOr<num> f() => futureOr«<num>»();',
      'Map<int, List<num>> g() => map«<int, num>»();',
      'List<num>? h(int? n) => n?.times«<num>»(1);',
      'num i(T Function<T>(T) call) => call«<num>»(1);',
    ]);
  }

  Future<void> test_constructorCalls() async {
    await assertRemoves([
      'Box<num> a() => Box«<num>»(1);',
      'Box<num>? b() => Box«<num>»(1);',
      'Box<num?> c() => Box«<num?>»(1);',
      'Box<num> d() => Box«<num>».twice(1);',
      'const Box<num> e = Box«<num>»(1);',
      'Box<Box<num>> f() => Box«<Box<num>>»(Box«<num>»(1));',
    ]);
  }

  Future<void> test_otherUsesOfAClassNameAreNotFlagged() async {
    await assertNoDiagnostics('''
${_prelude}Box<num> Function(num) a() => Box<num>.new;
Type b() => Box<num>;
Object c() => Box<num>(1);
''');
  }

  Future<void> test_collectionLiterals() async {
    await assertRemoves([
      'List<num> a() => «<num>»[1];',
      'List<num>? b() => «<num>»[1];',
      'Set<num> c() => «<num>»{};',
      'Set<num> d(Set<int> x) => «<num>»{...x};',
      'Map<int, num> e() => «<int, num>»{1: 1};',
      'const List<num> f = «<num>»[1];',
      'List<dynamic> g() => «<dynamic>»[1];',
    ]);
  }

  Future<void> test_argumentOfACallThatLosesItsTypeArgument() async {
    await assertRemoves([
      'List<List<num>> a() => listOf«<List<num>>»(«<num>»[1]);',
    ]);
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
    await assertRemoves([
      'List<T> cast<T>() => [];',
      'List<num> a() => cast«<num>»();',
    ]);
  }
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
