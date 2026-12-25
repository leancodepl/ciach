/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:ciach/ciach.dart';
import 'package:test/test.dart';

import '../support/dart_analyze.dart';
import '../support/temp_package.dart';

/// The unused parameters that `--remove` keeps because something other than a
/// call needs them. The scenario in `unused_parameters_test.dart` covers the
/// other reasons.
void main() {
  /// Runs `--remove` on a package with [files], checks that the code still
  /// compiles, and returns each unused parameter with whether it was kept.
  Future<Map<String, bool>> remove(Map<String, String> files) async {
    final root = writeTempPackage('parameters', files).path;
    final unused = (await Ciach(
      .new(rootPath: root, kinds: const {parameterKind}),
    ).run()).unused;

    removeDeclarations(unused, root);

    final analysis = await dartAnalyze(root);
    expect(
      analysis.exitCode,
      0,
      reason: '${analysis.stdout}\n${analysis.stderr}',
    );
    return {
      for (final finding in unused)
        finding.qualifiedName: finding.removalBlocked,
    };
  }

  test('keeps a parameter that a subclass passes on as `super.x`', () async {
    expect(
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
      {
        'Named.of.passed': true,
        'Named.of.unused': false,
        'Unnamed.new.unused': false,
        'Positional.new.passed': true,
        'Positional.new.unused': false,
      },
    );
  });

  test(
    'keeps a parameter only when an argument for it may have a side effect',
    () async {
      expect(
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
        {
          '_named.mode': false,
          '_named.type': false,
          '_named.list': false,
          '_named.constant': false,
          '_named.function': false,
          '_named.callInList': true,
          '_named.constantInSet': true,
          '_named.getter': true,
          '_named.sum': true,
        },
      );
    },
  );

  test(
    'keeps the parameters that the variants of a conditional import share',
    () async {
      expect(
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
        {
          'open.mode': true,
          'open.unused': true,
          'close.code': true,
          '_log.level': false,
          'Handle.new.id': true,
          'Handle._.secret': false,
        },
      );
    },
  );
}
