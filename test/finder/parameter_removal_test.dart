/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/dart_analyze.dart';
import '../support/temp_package.dart';

/// The unused parameters that `--remove` keeps because something other than a
/// call needs them. The scenario in `unused_parameters_test.dart` covers the
/// other reasons.
void main() {
  /// Runs `--remove` on the package at [root], checks that the code still
  /// compiles, and returns each unused parameter with whether it was kept.
  Future<Map<String, bool>> removeIn(String root) async {
    final unused = (await Ciach(
      .new(rootPath: root, kinds: const {parameterKind}),
    ).run()).unused;

    removeDeclarations(unused, root);

    await checkAnalyzes(root);
    return {
      for (final finding in unused)
        finding.qualifiedName: finding.removalBlocked,
    };
  }

  Future<Map<String, bool>> remove(Map<String, String> files) =>
      removeIn(writeTempPackage('parameters', files).path);

  test('keeps a parameter that a subclass passes on as `super.x`', () async {
    check(
      await remove({
        'lib/a.dart': '''
class Named {
  Named.of({int passed = 1, int unused = 2}) {
    print('named');
  }
}

class NamedChild extends Named {
  NamedChild({super.passed}) : super.of();
}

class LabeledChild extends Named {
  LabeledChild() : super.of(unused: 3);
}

class Unnamed {
  Unnamed({int unused = 1}) {
    print('unnamed');
  }
}

class UnnamedChild extends Unnamed {
  UnnamedChild() : super(unused: 2);
}

class Positional {
  Positional(int passed, {int unused = 2}) {
    print('positional');
  }
}

class PositionalChild extends Positional {
  PositionalChild(super.renamed) : super();
}

void main() {
  print(NamedChild(passed: 1));
  print(Named.of(unused: 1));
  print(LabeledChild());
  print(UnnamedChild());
  print(PositionalChild(1));
  print(Positional(1, unused: 1));
}
''',
      }),
    ).deepEquals({
      'Named.of.passed': true,
      'Named.of.unused': false,
      'Unnamed.new.unused': false,
      'Positional.new.passed': true,
      'Positional.new.unused': false,
    });
  });

  test(
    'keeps a parameter only when an argument for it may have a side effect',
    () async {
      check(
        await remove({
          'lib/a.dart': '''
enum Mode { light }

int count() => 1;

int get current => 1;

void _named({
  Object? mode,
  Object? type,
  Object? list,
  Object? constant,
  Object? function,
  Object? callInList,
  Object? constantInSet,
  Object? getter,
  Object? sum,
}) => print('named');

void main() => _named(
  mode: Mode.light,
  type: int,
  list: <int>[1, -2],
  constant: const Duration(seconds: 1),
  function: count,
  callInList: [count()],
  constantInSet: {const Object()},
  getter: current,
  sum: 1 + 2,
);
''',
        }),
      ).deepEquals({
        '_named.mode': false,
        '_named.type': false,
        '_named.list': false,
        '_named.constant': false,
        '_named.function': false,
        '_named.callInList': true,
        '_named.constantInSet': true,
        '_named.getter': true,
        '_named.sum': true,
      });
    },
  );

  test(
    'removes the arguments of calls inside an interpolated string',
    () async {
      final root = writeTempPackage('parameters', {
        'lib/a.dart': r'''
String only(int unused) => 'only';
String first(int unused, int x) => '$x';
String middle(int x, int unused, int y) => '$x$y';
String last(int x, int unused) => '$x';
String named(int x, {int unused = 1}) => '$x';
String negative(int x, int unused) => '$x';
String outer(String x, int unused) => x;
String inner(int unused) => 'inner';
String multiline(int x, int unused) => '$x';
String adjacent(int unused) => 'adjacent';
String constant(int x, Duration unused) => '$x';
String sideEffect(int x, int unused) => '$x';
''',
        'bin/main.dart': r'''
import 'package:parameters/a.dart';

int next() => 1;

void main() {
  final name = 'x';
  print('${only(1)}');
  print('a${first(1, 2)}b $name');
  print("${middle(1, 2, 3)}");
  print('${last(1, 2)}, 2)');
  print('${named(1, unused: 2)}');
  print('${negative(1, -2)}');
  print('${outer('${inner(1)}', 2)}');
  print("""
${multiline(
    1,
    2,
  )}
""");
  print('a' 'b ${adjacent(1)}' r'${adjacent(1)}');
  print('${constant(1, const Duration(seconds: 2))}');
  print('${sideEffect(1, next())}');
}
''',
      }).path;

      await removeIn(root);

      check(File(p.join(root, 'bin/main.dart')).readAsStringSync()).equals(r'''
import 'package:parameters/a.dart';

int next() => 1;

void main() {
  final name = 'x';
  print('${only()}');
  print('a${first(2)}b $name');
  print("${middle(1, 3)}");
  print('${last(1)}, 2)');
  print('${named(1)}');
  print('${negative(1)}');
  print('${outer('${inner()}')}');
  print("""
${multiline(
    1,
  )}
""");
  print('a' 'b ${adjacent()}' r'${adjacent(1)}');
  print('${constant(1)}');
  print('${sideEffect(1, next())}');
}
''');
    },
  );

  test('removes a parameter that is a function, as `int f(int)` is', () async {
    check(
      await remove({
        'lib/a.dart': '''
int twice(int x) => 2 * x;

void called(int f(int x), int unused(int x)) => print(f(1));
void nullable(int f(int x)?, int unused(int x)?) => print(f?.call(1));
void generic(T f<T>(T x), T unused<T>(T x)) => print(f(1));
void named({int f(int x) = twice, int unused(int x) = twice}) => print(f(1));
void sameName(int x, int unused(int x)) => print(x);

T same<T>(T x) => x;

void main() {
  called(twice, twice);
  nullable(twice, twice);
  generic(same, same);
  named(f: twice, unused: twice);
  sameName(1, twice);
}
''',
      }),
    ).deepEquals({
      'called.unused': false,
      'nullable.unused': false,
      'generic.unused': false,
      'named.unused': false,
      'sameName.unused': false,
    });
  });

  test('keeps a parameter in a list or a call that has comments', () async {
    check(
      await remove({
        'lib/a.dart': '''
void inList(int x, /* unused */ int unused) => print(x);
void inOptional(int x, {/* unused */ int unused = 1}) => print(x);
void inCall(int x, int unused) => print(x);
void withDocComment(int x, int unused) => print(x);
void clean(int x, int unused) => print(x);

void main() {
  inList(1, 2);
  inOptional(1, unused: 2);
  inCall(1, /* unused */ 2);
  withDocComment(
    1,
    /// Unused.
    2,
  );
  clean(1, 2);
}
''',
      }),
    ).deepEquals({
      'inList.unused': true,
      'inOptional.unused': true,
      'inCall.unused': true,
      'withDocComment.unused': true,
      'clean.unused': false,
    });
  });

  test(
    'keeps the parameters that the variants of a conditional import share',
    () async {
      check(
        await remove({
          'lib/stub.dart': '''
part 'stub_part.dart';

void open({int mode = 0, int unused = 1}) => _log('stub', 1);

void _log(String message, int level) => print(message);

class Handle {
  Handle(int id);

  Handle._(int secret);

  static Handle create() => Handle._(1);
}
''',
          'lib/stub_part.dart': '''
part of 'stub.dart';

void close({int code = 0}) => print('stub');
''',
          'lib/io.dart': '''
void open({required int mode, int unused = 1}) => print(mode);

void close({required int code}) => print(code);

class Handle {
  Handle(int id) {
    print(id);
  }

  static Handle create() => Handle(1);
}
''',
          'bin/main.dart': '''
import 'package:parameters/stub.dart'
    if (dart.library.io) 'package:parameters/io.dart';

void main() {
  open(mode: 1);
  close(code: 1);
  print(Handle(1));
  print(Handle.create());
}
''',
        }),
      ).deepEquals({
        'open.mode': true,
        'open.unused': true,
        'close.code': true,
        '_log.level': false,
        'Handle.new.id': true,
        'Handle._.secret': false,
      });
    },
  );
}
