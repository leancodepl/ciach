@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/ciach_kernel.dart';
import '../support/example_package.dart';

/// In a compiled binary (`dart compile exe`, `dart install`) the resolved
/// executable is ciach itself; it used to spawn itself as the server (#42).
void main() {
  late String binary;

  setUpAll(() async {
    await resolveExample();

    binary = await compileCiach(
      'exe',
      Platform.isWindows ? 'ciach.exe' : 'ciach',
    );
  });

  Future<ProcessResult> run(Map<String, String> environment) => Process.run(
    binary,
    [examplePath, '--no-progress', '--include', 'lib/orphans.dart'],
    environment: environment,
    includeParentEnvironment: false,
  );

  test('finds the SDK on PATH and analyzes', () async {
    final result = await run({'PATH': p.dirname(Platform.resolvedExecutable)});
    checkProcess(result)
      ..exitCode.equals(0)
      ..stdout.contains('UnusedClass');
  });

  test(
    'with no SDK on PATH, fails fast with a hint instead of hanging',
    () async {
      final result = await run({'PATH': p.dirname(binary)});
      check(result)
        ..exitCode.equals(2)
        ..stderr.which(
          .it()
            ..contains('Could not find a Dart SDK')
            ..contains('--dart')
            ..doesNotContain('pending request'),
        );
    },
  );
}
