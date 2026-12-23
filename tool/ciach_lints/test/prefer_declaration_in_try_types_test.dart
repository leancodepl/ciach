/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:test_reflective_loader/test_reflective_loader.dart';

import 'support/declaration_in_try.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferDeclarationInTryTypesTest);
  });
}

/// Tests of the type that the fix gives the declaration that it moves.
@reflectiveTest
class PreferDeclarationInTryTypesTest() extends DeclarationInTryTest {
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
  final int Function(int) same;
  final Iterable<int> values;
  final num length;
  final A either;
  final Wrapper<num> wrapped;
  try {
    ratio = 1;
    numbers = [1];
    count = read();
    same = identity;
    values = ready ? [1] : {1};
    length = text.length;
    either = c ?? d;
    wrapped = Wrapper(1);
    print([ratio, numbers, count, same, values, length, either]);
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
    final int Function(int) same = identity;
    final Iterable<int> values = ready ? [1] : {1};
    final num length = text.length;
    final A either = c ?? d;
    final Wrapper<num> wrapped = Wrapper(1);
    print([ratio, numbers, count, same, values, length, either]);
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

  Future<void> test_dotShorthandNamesTheTypeThatTheDeclarationDrops() async {
    await assertFlags(
      '''
import 'dart:async' as async;

class Box {}

class Wrapper<T>(final T value) {
  static Wrapper<T> of<T>(T value) => Wrapper(value);
}

void f(String text) {
  final int parsed;
  final int? maybe;
  final Box box;
  final Duration none;
  final List<int> zeros;
  final Duration delay;
  final async.Completer<int> done;
  final Wrapper<num> chosen;
  try {
    parsed = .parse(text);
    maybe = .tryParse(text);
    box = .new();
    none = const .new();
    zeros = .filled(2, 0);
    delay = .zero;
    done = .new();
    chosen = .of<num>(1);
    print([parsed, maybe, box, none, zeros, delay, done, chosen]);
  } on FormatException {
    print('failed');
  }
}
''',
      names: [
        'parsed',
        'maybe',
        'box',
        'none',
        'zeros',
        'delay',
        'done',
        'chosen',
      ],
      replacements: [
        'final parsed = …',
        'final maybe = …',
        'final box = …',
        'final none = …',
        'final zeros = …',
        'final delay = …',
        'final done = …',
        'final chosen = …',
      ],
      fixed: '''
import 'dart:async' as async;

class Box {}

class Wrapper<T>(final T value) {
  static Wrapper<T> of<T>(T value) => Wrapper(value);
}

void f(String text) {
  try {
    final parsed = int.parse(text);
    final maybe = int.tryParse(text);
    final box = Box();
    final none = const Duration();
    final zeros = List<int>.filled(2, 0);
    final delay = Duration.zero;
    final done = async.Completer<int>();
    final chosen = Wrapper.of<num>(1);
    print([parsed, maybe, box, none, zeros, delay, done, chosen]);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_dotShorthandThatInfersTypeArgumentsKeepsTheType() async {
    await assertFlags(
      '''
class Wrapper<T>(final T value) {
  static Wrapper<T> of<T>(T value) => Wrapper(value);
}

void f() {
  final List raw;
  final Wrapper<num> wrapped;
  try {
    raw = .filled(2, 0);
    wrapped = .of(1);
    print([raw, wrapped]);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['raw', 'wrapped'],
      replacements: ['final List raw = …', 'final Wrapper<num> wrapped = …'],
      fixed: '''
class Wrapper<T>(final T value) {
  static Wrapper<T> of<T>(T value) => Wrapper(value);
}

void f() {
  try {
    final List raw = .filled(2, 0);
    final Wrapper<num> wrapped = .of(1);
    print([raw, wrapped]);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  /// After `length = text.length;`, Dart treats `length` as a `num`, so
  /// `length.round()` compiles. After `final num? length = text.length;`, it
  /// doesn't.
  Future<void>
  test_nullableTypeLosesItsQuestionMarkForNonNullableValue() async {
    await assertFlags(
      '''
class Box(final int value);

typedef MaybeInt = int?;

void f(String text) {
  int? parsed;
  num? length = null;
  final double? ratio;
  int Function(int)? same;
  Box? box;
  MaybeInt count;
  dynamic any;
  try {
    parsed = int.parse(text);
    length = text.length;
    ratio = 1;
    same = (value) => value;
    box = .new(1);
    count = text.length;
    any = text.length;
    print([parsed.abs(), length.round(), ratio.round(), same(1), box.value]);
    print([count.abs(), any]);
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['parsed', 'length', 'ratio', 'same', 'box', 'count', 'any'],
      replacements: [
        'final parsed = …',
        'final num length = …',
        'final double ratio = …',
        'final int Function(int) same = …',
        'final box = …',
        'final count = …',
        'final dynamic any = …',
      ],
      fixed: '''
class Box(final int value);

typedef MaybeInt = int?;

void f(String text) {
  try {
    final parsed = int.parse(text);
    final num length = text.length;
    final double ratio = 1;
    final int Function(int) same = (value) => value;
    final box = Box(1);
    final count = text.length;
    final dynamic any = text.length;
    print([parsed.abs(), length.round(), ratio.round(), same(1), box.value]);
    print([count.abs(), any]);
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  Future<void> test_nullableTypeKeepsItsQuestionMarkForNullableValue() async {
    await assertFlags(
      '''
void f(int? Function() read) {
  num? value;
  try {
    value = read();
    print(value?.round());
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['value'],
      replacements: ['final num? value = …'],
      fixed: '''
void f(int? Function() read) {
  try {
    final num? value = read();
    print(value?.round());
  } on FormatException {
    print('failed');
  }
}
''',
    );
  }

  /// `MaybeNum` has no `?` that the fix can drop, and after
  /// `final MaybeNum length = text.length;`, `length.round()` wouldn't
  /// compile.
  Future<void> test_aliasOfNullableTypeIsFlaggedWithoutFix() async {
    await assertFlags(
      '''
typedef MaybeNum = num?;

void f(String text) {
  MaybeNum length;
  try {
    length = text.length;
    print(length.round());
  } on FormatException {
    print('failed');
  }
}
''',
      names: ['length'],
      replacements: ['final MaybeNum length = …'],
      fixed: null,
    );
  }
}
