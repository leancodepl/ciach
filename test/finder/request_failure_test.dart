@TestOn('!windows')
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/ciach_kernel.dart';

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

  // The real language server, except that requests of [method] at line 1, or
  // at the zero-based [failingLines], fail like the Dart server's do (or, with
  // [die], the server exits). With [failingFile], they fail for that file
  // instead.
  String proxyDart({
    bool die = false,
    Set<int> failingLines = const {0},
    String? failingFile,
    String method = 'textDocument/references',
  }) {
    final proxy = File(p.join(tmp.path, 'proxy.dart'))
      ..writeAsStringSync('''
import 'dart:async';
import 'dart:convert';
import 'dart:io';

const die = $die;

/// Splits a Content-Length-framed stream into message bodies.
Stream<String> frames(Stream<List<int>> input) async* {
  var buffer = <int>[];
  await for (final chunk in input) {
    buffer.addAll(chunk);
    while (true) {
      final text = latin1.decode(buffer);
      final headerEnd = text.indexOf('\\r\\n\\r\\n');
      if (headerEnd < 0) break;
      final length = int.parse(
        RegExp(r'Content-Length: (\\d+)').firstMatch(text)!.group(1)!,
      );
      final start = headerEnd + 4;
      if (buffer.length < start + length) break;
      yield utf8.decode(buffer.sublist(start, start + length));
      buffer = buffer.sublist(start + length);
    }
  }
}

void send(IOSink sink, String body) {
  final bytes = utf8.encode(body);
  sink.add(utf8.encode('Content-Length: \${bytes.length}\\r\\n\\r\\n'));
  sink.add(bytes);
}

Future<void> main(List<String> args) async {
  final server = await Process.start(${_quoted(Platform.resolvedExecutable)}, args);
  server.stderr.listen(stderr.add);
  unawaited(frames(server.stdout).forEach((body) => send(stdout, body)));
  unawaited(server.exitCode.then(exit));
  await for (final body in frames(stdin)) {
    final message = jsonDecode(body) as Map<String, Object?>;
    final params = message['params'];
    if (message['method'] == '$method' &&
        params is Map &&
        ${failingFile?.let((file) => "((params['textDocument'] as Map)['uri'] as String).endsWith('/$file')") ?? "const $failingLines.contains((params['position'] as Map)['line'])"}) {
      if (die) {
        stderr.writeln('Injected crash');
        exit(3);
      }
      const error = 'An error occurred while handling '
          '$method request';
      send(stdout, jsonEncode({
        'jsonrpc': '2.0',
        'id': message['id'],
        'error': {'code': -32001, 'message': error},
      }));
      send(stdout, jsonEncode({
        'jsonrpc': '2.0',
        'method': 'window/logMessage',
        'params': {
          'type': 1,
          'message': '\$error: Injected failure\\n#0      injected',
        },
      }));
      continue;
    }
    send(server.stdin, body);
  }
}
''');
    final script = File(p.join(tmp.path, 'dart'))
      ..writeAsStringSync('''
#!/bin/sh
exec ${_quoted(Platform.resolvedExecutable)} ${_quoted(proxy.path)} "\$@"
''');
    Process.runSync('chmod', ['+x', script.path]);
    return script.path;
  }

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
        .new(rootPath: packagePath, dartExecutable: proxyDart()),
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
          dartExecutable: proxyDart(failingLines: const {1}),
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
          dartExecutable: proxyDart(failingLines: const {1}),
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
            dartExecutable: proxyDart(failingLines: const {0, 9}),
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
          dartExecutable: proxyDart(failingLines: const {1}),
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
            method: 'textDocument/semanticTokens/full',
            failingFile: 'b.dart',
          ),
        ),
      ).run();

      expect(result.unused, isEmpty);
    },
  );

  test('a server that dies stops the run with its exit', () async {
    await expectLater(
      Ciach(
        .new(rootPath: packagePath, dartExecutable: proxyDart(die: true)),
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
        final result = await runCli(proxyDart(), ['--set-exit-if-changed']);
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
      final result = await runCli(proxyDart(), ['-v']);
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
      final result = await runCli(proxyDart(die: true));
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

String _quoted(String path) => "'${path.replaceAll("'", r"'\''")}'";
