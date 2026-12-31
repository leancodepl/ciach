@TestOn('!windows')
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/conventions/gen_l10n.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/ciach_kernel.dart';
import '../support/proxy_dart.dart';
import '../support/temp_dir.dart';
import '../support/temp_package.dart';

void main() {
  /// Scans a package with [files] through a server that does [altered] at each
  /// request of [method] at the zero-based [failingLines], or in [failingFile].
  /// The executable of the server is written to [serverDir].
  Future<FinderResult> scan(
    Map<String, String> files, {
    String method = 'textDocument/references',
    Set<int> failingLines = const {0},
    String? failingFile,
    AlteredRequest altered = .fail,
    Directory? serverDir,
    bool transitive = true,
    List<String> exportedPackages = const [],
    List<Translations> translations = const [],
  }) => Ciach(
    .new(
      rootPath: writeTempPackage('pkg', files).path,
      dartExecutable: proxyDart(
        serverDir ?? createTempDir(),
        method: method,
        failingLines: failingLines,
        failingFile: failingFile,
        altered: altered,
      ),
      transitive: transitive,
      exportedPackages: exportedPackages,
      translations: translations,
    ),
  ).run();

  test(
    'keeps the classes and constructors that a redirecting factory may name when the server cannot resolve it',
    () async {
      final result = await scan(
        {
          'lib/a.dart': '''
import 'b.dart';
abstract class Shape {
  factory Shape() = Circle;
  factory Shape.alias(int side) = Tile;
}
void main() => print([Shape(), Shape.alias(1)]);
''',
          'lib/b.dart': '''
import 'a.dart';
class Circle implements Shape {
  Circle();
}
class Square implements Shape {
  Square(int side);
}
typedef Tile = Square;
class Unused {}
''',
        },
        method: 'textDocument/definition',
        failingLines: const {2, 3},
      );

      check(result)
        ..unused.qualifiedNames.deepEquals(['Unused'])
        ..problems.namesAndLocations.which(
          .it()
            ..contains((name: 'Circle', location: 'lib/a.dart:3:21'))
            ..contains((name: 'Tile', location: 'lib/a.dart:4:35')),
        );
    },
  );

  test(
    'keeps the messages of an exported package when the server cannot give the semantic tokens of its API',
    () async {
      final result = await scan(
        {
          'lib/api.dart': '''
import 'src/strings.dart';
class Custom extends Strings {}
''',
          'lib/src/strings.dart': '''
class Strings {
  String get save => '';
}
''',
        },
        method: 'textDocument/semanticTokens/full',
        failingFile: 'lib/api.dart',
        exportedPackages: const ['**'],
        translations: const [
          (dartFile: 'lib/src/strings.dart', arbFile: 'en.arb'),
        ],
      );

      check(result).unused.qualifiedNames.isEmpty;
    },
  );

  test(
    'keeps every constructor when the server cannot find the superclass of a mixin application class',
    () async {
      final result = await scan(
        {
          'lib/a.dart': '''
import 'b.dart';
class Mix = Base with M;
''',
          'lib/b.dart': '''
mixin M {}
class Base {
  Base(int x) {
    print(x);
  }
}
class Unused {}
''',
          'lib/c.dart': '''
import 'a.dart';
void main() => print(Mix(1));
''',
        },
        method: 'textDocument/definition',
        failingLines: const {1},
      );

      check(result)
        ..unused.qualifiedNames.deepEquals(['Unused'])
        ..problems.namesAndLocations.deepEquals([
          (name: 'Mix', location: 'lib/a.dart:2:7'),
        ]);
    },
  );

  test(
    'keeps every unnamed constructor when the server cannot find the superclass of a class with a primary constructor',
    () async {
      final result = await scan(
        {
          'lib/a.dart': '''
// @dart=3.13
import 'b.dart';
class Sub() extends Base {}
void main() => print(Sub());
''',
          'lib/b.dart': '''
class Base {
  Base() {
    print('called');
  }
  Base.unused();
}
''',
        },
        method: 'dart/textDocument/super',
        failingLines: const {2},
      );

      check(result)
        ..unused.qualifiedNames.deepEquals(['Base.unused'])
        ..problems.namesAndLocations.deepEquals([
          (name: 'Sub', location: 'lib/a.dart:3:7'),
        ]);
    },
  );

  test(
    'keeps a type that only clauses name when the server cannot find its supertypes',
    () async {
      final result = await scan({
        'lib/a.dart': '''
mixin Mid {}
mixin Unused {}
class A with Mid, Unused {}
void main() => print(A());
''',
      }, method: 'textDocument/prepareTypeHierarchy');

      check(result)
        ..unused.qualifiedNames.deepEquals(['Unused'])
        ..problems.namesAndLocations.deepEquals([
          (name: 'Mid', location: 'lib/a.dart:1:7'),
        ]);
    },
  );

  test(
    'keeps the fields of a class that may be an FFI struct when the server cannot find its supertypes',
    () async {
      final result = await scan(
        {
          'lib/a.dart': '''
import 'dart:ffi';
final class Point extends Struct {
  @Int32()
  external int x;
}
void main() => print(sizeOf<Point>());
''',
        },
        method: 'textDocument/prepareTypeHierarchy',
        failingLines: const {1},
      );

      check(result)
        ..unused.isEmpty
        ..problems.namesAndLocations.deepEquals([
          (name: null, location: 'lib/a.dart:2:13'),
        ]);
    },
  );

  // The server fails the reference lookup on line 1.
  const brokenLookup = {
    'lib/a.dart': 'void brokenLookup() {}\nvoid reallyUnused() {}\n',
  };

  test(
    'a declaration the server fails on is kept and reported as a problem, and the run goes on',
    () async {
      check(await scan(brokenLookup))
        ..unused.qualifiedNames.deepEquals(['reallyUnused'])
        ..has('declarationsChecked', (f) => f.declarationsChecked).equals(1)
        ..problems.single.which(
          .it()
            ..name.equals('brokenLookup')
            ..location.equals('lib/a.dart:1:6')
            ..summary.equals('Could not find references; kept.')
            ..cause.equals('Injected failure')
            ..detail.equals('#0      injected'),
        );
    },
  );

  test(
    'a probed member whose full references the server fails to find is not reported as used only in tests',
    () async {
      // The members are on line 2, where the proxy fails references. Only the
      // test names `Helper`, so the probe finds only its uses of them.
      final result = await scan(
        {
          'lib/src/helper.dart': '''
class Helper {
  void run() {} void close() {}
}
''',
          'bin/make.dart': '''
import 'package:pkg/src/helper.dart';

Object make() => Helper();
''',
          'bin/main.dart': '''
import 'package:pkg/src/helper.dart';
import 'make.dart';

void main() => (make() as dynamic).close();
''',
          'test/helper_test.dart': '''
import 'package:pkg/src/helper.dart';

void main() => Helper()
  ..run()
  ..close();
''',
        },
        failingLines: const {1},
        exportedPackages: const ['**'],
      );

      check(result)
        ..has('testOnly', (f) => f.testOnly).isEmpty
        ..problems
            .has('names', (it) => it.map((problem) => problem.name))
            .unorderedEquals(['Helper.run', 'Helper.close']);
    },
  );

  test(
    'a probed member that dead code uses and whose full references the server fails to find is kept, with what it uses',
    () async {
      // The proxy fails the references of `run`, on line 2.
      final result = await scan(
        {
          'lib/a.dart': '''
class _Helper {
  void run() => _usedByRun();
}

void _usedByRun() {}

void _dead() => _Helper().run();

void main() => print(_Helper());
''',
        },
        failingLines: const {1},
      );

      check(result)
        ..unused.qualifiedNames.deepEquals(['_dead'])
        ..problems.single.name.equals('_Helper.run');
    },
  );

  for (final transitive in [false, true]) {
    test(
      'the members of a type that the server fails on are kept, and a member that one of them overrides is kept too (transitive: $transitive)',
      () async {
        // Only doc comments mention `Settings` and `Tinted`. The proxy fails
        // the references of both types, on lines 1 and 10.
        final result = await scan(
          {
            'lib/types.dart': '''
class Settings {
  static void reset() {}
}

class Shade {
  void tint() {}
}

/// Not [Settings].
class Tinted extends Shade {
  @override
  void tint() {}
}
''',
            'bin/main.dart': '''
import 'package:pkg/types.dart';

/// Not a [Tinted].
void main() => Shade();
''',
          },
          failingLines: const {0, 9},
          transitive: transitive,
        );

        check(
          result.unused.map((d) => (d.qualifiedName, d.removalBlocked, d.hint)),
        ).deepEquals([('Shade.tint', true, Verdict.overriddenHint)]);
      },
    );
  }

  test(
    'the other members of a class whose unnamed constructor the server fails on are reported',
    () async {
      final result = await scan(
        {
          'lib/counter.dart': '''
class Counter {
  Counter();
  void reset() {}
}
''',
          'bin/main.dart': '''
import 'package:pkg/counter.dart';

void main() => Counter();
''',
        },
        failingLines: const {1},
      );

      check(result)
        ..problems.single.name.equals('Counter.new')
        ..unused.qualifiedNames.deepEquals(['Counter.reset']);
    },
  );

  test(
    'keeps the optional parameters of a function that a file without tokens calls',
    () async {
      final result = await scan(
        {
          'lib/a.dart': 'void f({int passed = 1}) => print(passed);\n',
          'lib/b.dart': "import 'a.dart';\nvoid main() => f(passed: 2);\n",
        },
        method: 'textDocument/semanticTokens/full',
        failingFile: 'b.dart',
      );

      check(result.unused).isEmpty;
    },
  );

  test(
    'a declaration that the server answers `null` for is kept and reported as a problem',
    () async {
      check(await scan(brokenLookup, altered: .answerNull))
        ..unused.qualifiedNames.deepEquals(['reallyUnused'])
        ..problems.single.name.equals('brokenLookup');
    },
  );

  test(
    'code is not reported as unused when the server restarts its analysis during the scan',
    () async {
      final serverDir = createTempDir();
      // ciach doesn't look for the uses of a class in another way when the
      // server finds none.
      final result = await scan(
        {
          'lib/a.dart': '''
class Used {}
void reallyUnused() {}
void main() => print(Used());
''',
        },
        altered: .restart,
        serverDir: serverDir,
      );

      check(File(p.join(serverDir.path, 'restarted')).existsSync()).isTrue;
      check(result)
        ..unused.qualifiedNames.deepEquals(['reallyUnused'])
        ..problems.isEmpty;
    },
  );

  test(
    'a server that dies while ciach checks the markers does not stop the run',
    () async {
      final result = await scan({
        'lib/a.dart': '''
int used() => 1; // ciach:ignore
int unused() => 1;
void main() => print(used());
''',
      }, altered: .die);

      check(result)
        ..unused.qualifiedNames.deepEquals(['unused'])
        ..problems.isEmpty;
    },
  );

  test('a server that dies stops the run with its exit', () async {
    await check(
      scan(brokenLookup, altered: .die),
    ).throws<AnalysisServerExitedException>(
      .it()
        ..has('exitCode', (e) => e.exitCode).equals(3)
        ..has('stderr', (e) => e.stderr).contains('Injected crash'),
    );
  });

  group('the CLI', () {
    late String ciachKernel;

    setUpAll(() async => ciachKernel = await compileCiachKernel());

    Future<ProcessResult> runCli(
      List<String> arguments, {
      AlteredRequest altered = .fail,
    }) => Process.run(Platform.resolvedExecutable, [
      ciachKernel,
      writeTempPackage('pkg', brokenLookup).path,
      '--no-progress',
      // A local run, whatever CI the test itself is on.
      '--no-ci',
      // The fixture's library is its API.
      '--exported-packages=',
      '--dart',
      proxyDart(createTempDir(), altered: altered),
      ...arguments,
    ]);

    test(
      'reports the declaration as not analyzed and exits as usual',
      () async {
        final result = await runCli(['--set-exit-if-changed']);

        checkProcess(result)
          ..exitCode.equals(1)
          // Problems are results, so stderr stays clean.
          ..stderr.doesNotContain('brokenLookup')
          ..stdout
              .has('sections', (s) => s.split('Not analyzed (1)'))
              .which(
                .it()
                  ..length.equals(2)
                  ..first.which(
                    .it()
                      ..contains('reallyUnused')
                      ..doesNotContain('brokenLookup'),
                  )
                  ..last.which(
                    .it()
                      ..contains('''
  Could not find references; kept.
    Injected failure
    lib/a.dart
      1:6  brokenLookup
''')
                      ..contains('-v shows the stack traces')
                      ..contains('· 1 not analyzed')
                      ..doesNotContain('#0'),
                  ),
              );
      },
    );

    test('with -v, narrates the problem once as it happens', () async {
      final result = await runCli(['-v']);

      checkProcess(result)
        ..exitCode.equals(0)
        ..stderr
            .has(
              'problem lines',
              '[finder]  lib/a.dart:1:6 (brokenLookup): '.allMatches,
            )
            .length
            .equals(1)
        ..stdout.contains('      #0      injected');
    });

    test('says the server died, without a stack trace', () async {
      final result = await runCli([], altered: .die);

      checkProcess(result)
        ..exitCode.equals(2)
        ..stderr.which(
          .it()
            ..contains('error: The Dart analysis server')
            ..contains('exited unexpectedly with code 3')
            ..contains('Injected crash')
            ..doesNotContain('#0'),
        );
    });
  });
}

extension AnalysisProblemsChecks on Subject<List<AnalysisProblem>> {
  Subject<Iterable<({String? name, String location})>> get namesAndLocations =>
      has(
        'namesAndLocations',
        (ps) => ps.map((p) => (name: p.name, location: p.location)),
      );
}
