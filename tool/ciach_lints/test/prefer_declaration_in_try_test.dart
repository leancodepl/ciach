/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:ciach_lints/src/prefer_declaration_in_try.dart';
import 'package:test/test.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/fixes.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferDeclarationInTryTest);
  });
}

@reflectiveTest
class PreferDeclarationInTryTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = PreferDeclarationInTry();
    super.setUp();
  }

  /// Checks that the declarations of [names] in [code] are flagged, in that
  /// order, with the [replacements] as the suggestions, and that the fix
  /// turns [code] into [fixed], which compiles with no diagnostics. With
  /// [fixed] `null`, checks that the fix edits nothing.
  Future<void> assertFlags(
    String code, {
    required List<String> names,
    required List<String> replacements,
    required String? fixed,
  }) async {
    await assertDiagnostics(code, [
      for (final (index, name) in names.indexed)
        lint(
          code.indexOf(RegExp('\\b$name;|\\b$name = null;')),
          name.length,
          messageContainsAll: ["'${replacements[index]}'"],
        ),
    ]);
    expect(
      await applyFixes(
        code,
        PreferDeclarationInTry.code,
        MoveDeclarationIntoTry.new,
      ),
      fixed,
    );
    if (fixed != null) {
      final file = newFile('$testPackageLibPath/fixed.dart', fixed);
      expect((await resolveFile(file.path)).diagnostics, isEmpty);
    }
  }

  Future<void> test_typedDeclarationMovesWithoutItsType() async {
    await assertFlags(
      '''
int? f(String text) {
  final int value;
  try {
    value = int.parse(text);
    print(value);
  } on FormatException {
    return null;
  }
  return 0;
}
''',
      names: ['value'],
      replacements: ['final value = …'],
      fixed: '''
int? f(String text) {
  try {
    final value = int.parse(text);
    print(value);
  } on FormatException {
    return null;
  }
  return 0;
}
''',
    );
  }

  Future<void> test_nullableDeclarationInitializedToNullMoves() async {
    await assertFlags(
      '''
void f(String? Function() read) {
  String? text = null;
  try {
    text = read();
    print(text);
  } finally {
    print('done');
  }
}
''',
      names: ['text'],
      replacements: ['final text = …'],
      fixed: '''
void f(String? Function() read) {
  try {
    final text = read();
    print(text);
  } finally {
    print('done');
  }
}
''',
    );
  }

  Future<void> test_lateDeclarationMovesWithoutLate() async {
    await assertFlags(
      '''
void f(int Function() read) {
  late final int value;
  try {
    value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['final value = …'],
      fixed: '''
void f(int Function() read) {
  try {
    final value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_eachOfSeveralDeclarationsBeforeTheTryMoves() async {
    await assertFlags(
      '''
void f(int Function() read) {
  final int first;
  final int second;
  try {
    first = read();
    second = read();
    print(first + second);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['first', 'second'],
      replacements: ['final first = …', 'final second = …'],
      fixed: '''
void f(int Function() read) {
  try {
    final first = read();
    final second = read();
    print(first + second);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_declarationInSwitchCaseMoves() async {
    await assertFlags(
      '''
void f(int kind, int Function() read) {
  switch (kind) {
    case 0:
      final int value;
      try {
        value = read();
        print(value);
      } on FormatException {
        print('failed');
      }
  }
}
''',
      names: ['value'],
      replacements: ['final value = …'],
      fixed: '''
void f(int kind, int Function() read) {
  switch (kind) {
    case 0:
      try {
        final value = read();
        print(value);
      } on FormatException {
        print('failed');
      }
  }
}
''',
    );
  }

  Future<void> test_typeMovesWhenTheValueTakesItFromTheDeclaration() async {
    await assertFlags(
      '''
T identity<T>(T value) => value;

abstract class A {}

abstract class B {}

class C implements A, B {}

class D implements A, B {}

class Wrapper<T>(final T value);

void f(bool ready, String text, C? c, D d, T Function<T>() read) {
  final double ratio;
  final List<num> numbers;
  final int count;
  final int parsed;
  final int Function(int) same;
  final Iterable<int> values;
  final num length;
  final A either;
  final Wrapper<num> wrapped;
  try {
    ratio = 1;
    numbers = [1];
    count = read();
    parsed = .parse(text);
    same = identity;
    values = ready ? [1] : {1};
    length = text.length;
    either = c ?? d;
    wrapped = Wrapper(1);
    print([ratio, numbers, count, parsed, same, values, length, either]);
    print(wrapped);
  } on FormatException {
    print('failed');
  }
}
''',
      names: [
        'ratio',
        'numbers',
        'count',
        'parsed',
        'same',
        'values',
        'length',
        'either',
        'wrapped',
      ],
      replacements: [
        'final double ratio = …',
        'final List<num> numbers = …',
        'final int count = …',
        'final int parsed = …',
        'final int Function(int) same = …',
        'final Iterable<int> values = …',
        'final num length = …',
        'final A either = …',
        'final Wrapper<num> wrapped = …',
      ],
      fixed: '''
T identity<T>(T value) => value;

abstract class A {}

abstract class B {}

class C implements A, B {}

class D implements A, B {}

class Wrapper<T>(final T value);

void f(bool ready, String text, C? c, D d, T Function<T>() read) {
  try {
    final double ratio = 1;
    final List<num> numbers = [1];
    final int count = read();
    final int parsed = .parse(text);
    final int Function(int) same = identity;
    final Iterable<int> values = ready ? [1] : {1};
    final num length = text.length;
    final A either = c ?? d;
    final Wrapper<num> wrapped = Wrapper(1);
    print([ratio, numbers, count, parsed, same, values, length, either]);
    print(wrapped);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_typeIsDroppedWhenTheValueHasItsOwnType() async {
    await assertFlags(
      '''
class Box {}

class Pair<T>(final T value);

Future<void> f(
  bool ready,
  int base,
  int? maybe,
  Object other,
  Future<int> later,
  Pair<String> pair,
  T Function<T>() read,
) async {
  final bool flag;
  final int one;
  final double half;
  final String name;
  final int sum;
  final int forced;
  final bool negated;
  final int awaited;
  final int cast;
  final bool checked;
  final int size;
  final Box box;
  final Pair<int> typed;
  try {
    flag = true;
    one = 1;
    half = 0.5;
    name = 'a';
    sum = base + read<int>();
    forced = maybe!;
    negated = !ready;
    awaited = await later;
    checked = other is int;
    cast = (other as int);
    size = pair.value.length;
    box = Box();
    typed = Pair<int>(1);
    print([flag, one, half, name, sum, forced, negated, awaited, cast, checked, size, box, typed]);
  } on FormatException {
    print('failed');
  }
}
''',
      names: [
        'flag',
        'one',
        'half',
        'name',
        'sum',
        'forced',
        'negated',
        'awaited',
        'cast',
        'checked',
        'size',
        'box',
        'typed',
      ],
      replacements: [
        'final flag = …',
        'final one = …',
        'final half = …',
        'final name = …',
        'final sum = …',
        'final forced = …',
        'final negated = …',
        'final awaited = …',
        'final cast = …',
        'final checked = …',
        'final size = …',
        'final box = …',
        'final typed = …',
      ],
      fixed: '''
class Box {}

class Pair<T>(final T value);

Future<void> f(
  bool ready,
  int base,
  int? maybe,
  Object other,
  Future<int> later,
  Pair<String> pair,
  T Function<T>() read,
) async {
  try {
    final flag = true;
    final one = 1;
    final half = 0.5;
    final name = 'a';
    final sum = base + read<int>();
    final forced = maybe!;
    final negated = !ready;
    final awaited = await later;
    final checked = other is int;
    final cast = (other as int);
    final size = pair.value.length;
    final box = Box();
    final typed = Pair<int>(1);
    print([flag, one, half, name, sum, forced, negated, awaited, cast, checked, size, box, typed]);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_untypedDeclarationOfDynamicValueMovesWithoutType() async {
    await assertFlags(
      '''
void f(dynamic Function() read) {
  final value;
  try {
    value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['final value = …'],
      fixed: '''
void f(dynamic Function() read) {
  try {
    final value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_untypedDeclarationOfTypedValueIsFlaggedWithoutFix() async {
    await assertFlags(
      '''
void f(int Function() read) {
  var value;
  try {
    value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['final value = …'],
      fixed: null,
    );
  }

  Future<void> test_declarationWithCommentIsFlaggedWithoutFix() async {
    await assertFlags(
      '''
void f(int Function() read) {
  // The value that was read.
  final int value;
  try {
    value = read();
    print(value);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['final value = …'],
      fixed: null,
    );
  }
}
