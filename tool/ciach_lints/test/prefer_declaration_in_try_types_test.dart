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
    await assertMoves(
      '''
T identity<T>(T value) => value;

abstract class A {}

abstract class B {}

class C implements A, B {}

class D implements A, B {}

class Wrapper<T>(final T value);

void f(bool ready, String text, C? c, D d, T Function<T>() read) {
  final double /*[0*/ratio/*0]*/;
  final List<num> /*[1*/numbers/*1]*/;
  final int /*[2*/count/*2]*/;
  final int Function(int) /*[3*/same/*3]*/;
  final Iterable<int> /*[4*/values/*4]*/;
  final num /*[5*/length/*5]*/;
  final A /*[6*/either/*6]*/;
  final Wrapper<num> /*[7*/wrapped/*7]*/;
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
      [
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
    await assertMoves(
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
  final bool /*[0*/flag/*0]*/;
  final int /*[1*/one/*1]*/;
  final double /*[2*/half/*2]*/;
  final String /*[3*/name/*3]*/;
  final int /*[4*/sum/*4]*/;
  final int /*[5*/forced/*5]*/;
  final bool /*[6*/negated/*6]*/;
  final int /*[7*/awaited/*7]*/;
  final int /*[8*/cast/*8]*/;
  final bool /*[9*/checked/*9]*/;
  final int /*[10*/size/*10]*/;
  final Box /*[11*/box/*11]*/;
  final Pair<int> /*[12*/typed/*12]*/;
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
      [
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
    await assertMoves(
      '''
import 'dart:async' as async;

class Box {}

class Wrapper<T>(final T value) {
  static Wrapper<T> of<T>(T value) => Wrapper(value);
}

void f(String text) {
  final int /*[0*/parsed/*0]*/;
  final int? /*[1*/maybe/*1]*/;
  final Box /*[2*/box/*2]*/;
  final Duration /*[3*/none/*3]*/;
  final List<int> /*[4*/zeros/*4]*/;
  final Duration /*[5*/delay/*5]*/;
  final async.Completer<int> /*[6*/done/*6]*/;
  final Wrapper<num> /*[7*/chosen/*7]*/;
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
      [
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
    await assertMoves(
      '''
class Wrapper<T>(final T value) {
  static Wrapper<T> of<T>(T value) => Wrapper(value);
}

void f() {
  final List /*[0*/raw/*0]*/;
  final Wrapper<num> /*[1*/wrapped/*1]*/;
  try {
    raw = .filled(2, 0);
    wrapped = .of(1);
    print([raw, wrapped]);
  } on FormatException {
    print('failed');
  }
}
''',
      ['final List raw = …', 'final Wrapper<num> wrapped = …'],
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
    await assertMoves(
      '''
class Box(final int value);

typedef MaybeInt = int?;

void f(String text) {
  int? /*[0*/parsed/*0]*/;
  num? /*[1*/length/*1]*/ = null;
  final double? /*[2*/ratio/*2]*/;
  int Function(int)? /*[3*/same/*3]*/;
  Box? /*[4*/box/*4]*/;
  MaybeInt /*[5*/count/*5]*/;
  dynamic /*[6*/any/*6]*/;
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
      [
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
    await assertMoves(
      '''
void f(int? Function() read) {
  num? [!value!];
  try {
    value = read();
    print(value?.round());
  } on FormatException {
    print('failed');
  }
}
''',
      ['final num? value = …'],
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
    await assertMoves(
      '''
typedef MaybeNum = num?;

void f(String text) {
  MaybeNum [!length!];
  try {
    length = text.length;
    print(length.round());
  } on FormatException {
    print('failed');
  }
}
''',
      ['final MaybeNum length = …'],
      fixed: null,
    );
  }
}
