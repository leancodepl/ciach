@TestOn('!windows')
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/ciach_kernel.dart';
import '../support/proxy_dart.dart';

void main() {
  late Directory tmp;
  late String packagePath;

  setUp(() {
    tmp = .systemTemp.createTempSync('ciach_request_failure_');
    packagePath = p.join(tmp.path, 'pkg');
    File(p.join(packagePath, 'pubspec.yaml'))
      ..createSync(recursive: true)
      ..writeAsStringSync('''
name: pkg
environment:
  sdk: ^3.10.0
''');
    File(p.join(packagePath, '.dart_tool', 'package_config.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '{"configVersion": 2, "packages": [{"name": "pkg", "rootUri": "../", '
        '"packageUri": "lib/", "languageVersion": "3.10"}]}',
      );
    // The fake server fails the reference lookup on line 1.
    File(p.join(packagePath, 'lib', 'a.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('void brokenLookup() {}\nvoid reallyUnused() {}\n');
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String name, String contents) =>
      File(p.join(packagePath, 'lib', name)).writeAsStringSync(contents);

  test(
    'keeps the classes and constructors that a redirecting factory may name when the server cannot resolve it',
    () async {
      write('a.dart', '''
import 'b.dart';
abstract class Shape {
  factory Shape() = Circle;
  factory Shape.alias(int side) = Tile;
}
void main() => print([Shape(), Shape.alias(1)]);
''');
      write('b.dart', '''
import 'a.dart';
class Circle implements Shape {
  Circle();
}
class Square implements Shape {
  Square(int side);
}
typedef Tile = Square;
class Unused {}
''');

      final result = await Ciach(
        .new(
          rootPath: packagePath,
          dartExecutable: proxyDart(
            tmp,
            method: 'textDocument/definition',
            failingLines: const {2, 3},
          ),
        ),
      ).run();

      expect(result.unused.map((d) => d.name), ['Unused']);
      expect(
        result.problems.map((problem) => (problem.name, problem.location)),
        containsAll([
          ('Circle', 'lib/a.dart:3:21'),
          ('Tile', 'lib/a.dart:4:35'),
        ]),
      );
    },
  );

  test(
    'keeps every constructor when the server cannot find the superclass of a mixin application class',
    () async {
      write('a.dart', '''
import 'b.dart';
class Mix = Base with M;
''');
      write('b.dart', '''
mixin M {}
class Base {
  Base(int x) {
    print(x);
  }
}
class Unused {}
''');
      write('c.dart', '''
import 'a.dart';
void main() => print(Mix(1));
''');

      final result = await Ciach(
        .new(
          rootPath: packagePath,
          dartExecutable: proxyDart(
            tmp,
            method: 'textDocument/definition',
            failingLines: const {1},
          ),
        ),
      ).run();

      expect(result.unused.map((d) => d.name), ['Unused']);
      expect(
        result.problems.map((problem) => (problem.name, problem.location)),
        [('Mix', 'lib/a.dart:2:7')],
      );
    },
  );

  test(
    'keeps a type that only clauses name when the server cannot find its supertypes',
    () async {
      write('a.dart', '''
mixin Mid {}
mixin Unused {}
class A with Mid, Unused {}
void main() => print(A());
''');

      final result = await Ciach(
        .new(
          rootPath: packagePath,
          dartExecutable: proxyDart(
            tmp,
            method: 'textDocument/prepareTypeHierarchy',
          ),
        ),
      ).run();

      expect(result.unused.map((d) => d.name), ['Unused']);
      expect(
        result.problems.map((problem) => (problem.name, problem.location)),
        [('Mid', 'lib/a.dart:1:7')],
      );
    },
  );

  test(
    'keeps the fields of a class that may be an FFI struct when the server cannot find its supertypes',
    () async {
      write('a.dart', '''
import 'dart:ffi';
final class Point extends Struct {
  @Int32()
  external int x;
}
void main() => print(sizeOf<Point>());
''');

      final result = await Ciach(
        .new(
          rootPath: packagePath,
          dartExecutable: proxyDart(
            tmp,
            method: 'textDocument/prepareTypeHierarchy',
            failingLines: const {1},
          ),
        ),
      ).run();

      expect(result.unused, isEmpty);
      expect(
        result.problems.map((problem) => (problem.name, problem.location)),
        [(null, 'lib/a.dart:2:13')],
      );
    },
  );

  test(
    'a declaration the server fails on is kept and reported as a problem, and the run goes on',
    () async {
      final result = await Ciach(
        .new(rootPath: packagePath, dartExecutable: proxyDart(tmp)),
      ).run();

      expect(result.unused.map((d) => d.name), ['reallyUnused']);
      expect(result.declarationsChecked, 1);
      final problem = result.problems.single;
      expect(problem.name, 'brokenLookup');
      expect(problem.location, 'lib/a.dart:1:6');
      expect(problem.summary, 'Could not find references; kept.');
      expect(problem.cause, 'Injected failure');
      expect(problem.detail, '#0      injected');
    },
  );

  test(
    'a probed member whose full references the server fails to find is not reported as used only in tests',
    () async {
      // The members are on line 2, where the proxy fails references. Only the
      // test names `Helper`, so the probe finds only its uses of them.
      for (final MapEntry(key: path, value: contents) in {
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
      }.entries) {
        File(p.join(packagePath, path))
          ..createSync(recursive: true)
          ..writeAsStringSync(contents);
      }

      final result = await Ciach(
        .new(
          rootPath: packagePath,
          dartExecutable: proxyDart(tmp, failingLines: const {1}),
          exportedPackages: const ['**'],
        ),
      ).run();

      expect(result.testOnly, isEmpty);
      expect(
        result.problems.map((problem) => problem.name),
        containsAll(['Helper.run', 'Helper.close']),
      );
    },
  );

  test(
    'a probed member that dead code uses and whose full references the server fails to find is kept, with what it uses',
    () async {
      // The proxy fails the references of `run`, on line 2.
      File(p.join(packagePath, 'lib', 'a.dart')).writeAsStringSync('''
class _Helper {
  void run() => _usedByRun();
}

void _usedByRun() {}

void _dead() => _Helper().run();

void main() => print(_Helper());
''');

      final result = await Ciach(
        .new(
          rootPath: packagePath,
          dartExecutable: proxyDart(tmp, failingLines: const {1}),
        ),
      ).run();

      expect(result.unused.map((d) => d.qualifiedName), ['_dead']);
      expect(result.problems.single.name, '_Helper.run');
    },
  );

  for (final transitive in [false, true]) {
    test(
      'the members of a type that the server fails on are kept, and so is a member that one of them overrides (transitive: $transitive)',
      () async {
        // Only doc comments mention `Settings` and `Tinted`. The proxy fails
        // the references of both types, on lines 1 and 10.
        File(p.join(packagePath, 'lib', 'types.dart')).writeAsStringSync('''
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
''');
        File(p.join(packagePath, 'bin', 'main.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync('''
import 'package:pkg/types.dart';

/// Not a [Tinted].
void main() => Shade();
''');

        final result = await Ciach(
          .new(
            rootPath: packagePath,
            dartExecutable: proxyDart(tmp, failingLines: const {0, 9}),
            transitive: transitive,
          ),
        ).run();

        expect(
          result.unused.map((d) => (d.qualifiedName, d.removalBlocked, d.hint)),
          [
            ('reallyUnused', false, null),
            ('Shade.tint', true, Verdict.overriddenHint),
          ],
        );
      },
    );
  }

  test(
    'the other members of a class whose unnamed constructor the server fails on are reported',
    () async {
      File(p.join(packagePath, 'lib', 'counter.dart')).writeAsStringSync('''
class Counter {
  Counter();
  void reset() {}
}
''');
      File(p.join(packagePath, 'bin', 'main.dart'))
        ..createSync(recursive: true)
        ..writeAsStringSync('''
import 'package:pkg/counter.dart';

void main() => Counter();
''');

      final result = await Ciach(
        .new(
          rootPath: packagePath,
          includeGlobs: const ['lib/counter.dart'],
          dartExecutable: proxyDart(tmp, failingLines: const {1}),
        ),
      ).run();

      expect(result.problems.single.name, 'Counter.new');
      expect(result.unused.map((d) => d.qualifiedName), ['Counter.reset']);
    },
  );

  test(
    'keeps the optional parameters of a function that a file without tokens calls',
    () async {
      write('a.dart', 'void f({int passed = 1}) => print(passed);\n');
      write('b.dart', "import 'a.dart';\nvoid main() => f(passed: 2);\n");

      final result = await Ciach(
        .new(
          rootPath: packagePath,
          dartExecutable: proxyDart(
            tmp,
            method: 'textDocument/semanticTokens/full',
            failingFile: 'b.dart',
          ),
        ),
      ).run();

      expect(result.unused, isEmpty);
    },
  );

  test(
    'a declaration that the server answers `null` for is kept and reported as a problem',
    () async {
      final result = await Ciach(
        .new(
          rootPath: packagePath,
          dartExecutable: proxyDart(tmp, altered: .answerNull),
        ),
      ).run();

      expect(result.unused.map((d) => d.name), ['reallyUnused']);
      expect(result.problems.single.name, 'brokenLookup');
    },
  );

  test(
    'code is not reported as unused when the server restarts its analysis during the scan',
    () async {
      // ciach doesn't look for the uses of a class in another way when the
      // server finds none.
      write('a.dart', '''
class Used {}
void reallyUnused() {}
void main() => print(Used());
''');

      final result = await Ciach(
        .new(
          rootPath: packagePath,
          dartExecutable: proxyDart(tmp, altered: .restart),
        ),
      ).run();

      expect(File(p.join(tmp.path, 'restarted')).existsSync(), isTrue);
      expect(result.unused.map((d) => d.name), ['reallyUnused']);
      expect(result.problems, isEmpty);
    },
  );

  test('a server that dies stops the run with its exit', () async {
    await expectLater(
      Ciach(
        .new(
          rootPath: packagePath,
          dartExecutable: proxyDart(tmp, altered: .die),
        ),
      ).run(),
      throwsA(
        isA<AnalysisServerExitedException>()
            .having((e) => e.exitCode, 'exitCode', 3)
            .having((e) => e.stderr, 'stderr', contains('Injected crash')),
      ),
    );
  });

  group('the CLI', () {
    late String ciachKernel;

    setUpAll(() async => ciachKernel = await compileCiachKernel());

    Future<ProcessResult> runCli(String dart, [List<String> args = const []]) =>
        Process.run(Platform.resolvedExecutable, [
          ciachKernel,
          packagePath,
          '--no-progress',
          // A local run, whatever CI the test itself is on.
          '--no-ci',
          // The fixture's library is its API.
          '--exported-packages=',
          '--dart',
          dart,
          ...args,
        ]);

    test(
      'reports the declaration as not analyzed and exits as usual',
      () async {
        final result = await runCli(proxyDart(tmp), ['--set-exit-if-changed']);
        expect(
          result.exitCode,
          1,
          reason: '${result.stdout}\n${result.stderr}',
        );
        final stdout = result.stdout as String;
        final notAnalyzed = stdout.indexOf('Not analyzed (1)');
        expect(notAnalyzed, isNonNegative, reason: stdout);
        final findings = stdout.substring(0, notAnalyzed);
        expect(findings, contains('reallyUnused'));
        expect(findings, isNot(contains('brokenLookup')));
        expect(
          stdout.substring(notAnalyzed),
          allOf(
            contains('''
  Could not find references; kept.
    Injected failure
    lib/a.dart
      1:6  brokenLookup
'''),
            contains('-v shows the stack traces'),
            contains('· 1 not analyzed'),
            isNot(contains('#0')),
          ),
        );
        // Problems are results, so stderr stays clean.
        expect(result.stderr, isNot(contains('brokenLookup')));
      },
    );

    test('with -v, narrates the problem once as it happens', () async {
      final result = await runCli(proxyDart(tmp), ['-v']);
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
      final stderr = result.stderr as String;
      expect(
        '[finder]  lib/a.dart:1:6 (brokenLookup): '.allMatches(stderr),
        hasLength(1),
        reason: stderr,
      );
      expect(result.stdout, contains('      #0      injected'));
    });

    test('says the server died, without a stack trace', () async {
      final result = await runCli(proxyDart(tmp, altered: .die));
      expect(result.exitCode, 2, reason: '${result.stdout}\n${result.stderr}');
      expect(
        result.stderr,
        allOf(
          contains('error: The Dart analysis server'),
          contains('exited unexpectedly with code 3'),
          contains('Injected crash'),
          isNot(contains('#0')),
        ),
      );
    });
  });
}
