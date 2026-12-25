@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/temp_dir.dart';

/// In a compiled binary (`dart compile exe`, `dart install`) the resolved
/// executable is ciach itself; it used to spawn itself as the server (#42).
void main() {
  final fixturePath = p.join(Directory.current.path, 'example');
  final sdkBin = p.dirname(Platform.resolvedExecutable);
  late Directory tmp;
  late String binary;

  setUpAll(() async {
    final config = File(
      p.join(fixturePath, '.dart_tool', 'package_config.json'),
    );
    if (!config.existsSync()) {
      final result = await Process.run(Platform.resolvedExecutable, [
        'pub',
        'get',
      ], workingDirectory: fixturePath);
      check(
        result.exitCode,
        because: '${result.stdout}\n${result.stderr}',
      ).equals(0);
    }

    tmp = createTempDir();
    binary = p.join(tmp.path, Platform.isWindows ? 'ciach.exe' : 'ciach');
    final compile = await Process.run(Platform.resolvedExecutable, [
      'compile',
      'exe',
      p.join('bin', 'ciach.dart'),
      '-o',
      binary,
    ]);
    check(
      compile.exitCode,
      because: '${compile.stdout}\n${compile.stderr}',
    ).equals(0);
  });

  Future<ProcessResult> run(Map<String, String> environment) => Process.run(
    binary,
    [fixturePath, '--no-progress', '--include', 'lib/orphans.dart'],
    environment: environment,
    includeParentEnvironment: false,
  );

  test('finds the SDK on PATH and analyzes', () async {
    final result = await run({'PATH': sdkBin});
    check(
      result.exitCode,
      because: '${result.stdout}\n${result.stderr}',
    ).equals(0);
    check(result.stdout).isA<String>().contains('UnusedClass');
  });

  test(
    'with no SDK on PATH, fails fast with a hint instead of hanging',
    () async {
      final result = await run({'PATH': tmp.path});
      check(result.exitCode).equals(2);
      check(result.stderr).isA<String>()
        ..contains('Could not find a Dart SDK')
        ..contains('--dart')
        ..doesNotContain('pending request');
    },
  );
}
