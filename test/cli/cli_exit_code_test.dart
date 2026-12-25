/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/cli/ci.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/ciach_kernel.dart';

void main() {
  // Drives the real binary and asserts its exit code.
  final fixturePath = p.join(Directory.current.path, 'example');
  late String ciachKernel;

  setUpAll(() async {
    ciachKernel = await compileCiachKernel();
    // pub get first: the analyzer needs the fixture's package_config.json.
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
  });

  /// Runs ciach on the fixture. Every runner's variable is blanked first, so
  /// the CI the test itself is on neither shows through nor outranks the one
  /// [environment] sets: a run is local unless a test says otherwise.
  Future<ProcessResult> runCli(
    List<String> args, {
    Map<String, String> environment = const {},
    String? workingDirectory,
  }) => Process.run(
    Platform.resolvedExecutable,
    [ciachKernel, fixturePath, '--no-progress', ...args],
    workingDirectory: workingDirectory,
    environment: {
      for (final runner in CiRunner.values) ...{
        runner.variable: '',
        ?runner.checkoutVariable: '',
      },
      ...environment,
    },
  );

  // orphans.dart: unused public only; greeting.dart: also an unused private one.
  const publicOnly = ['--include', 'lib/orphans.dart'];
  const withPrivate = ['--include', 'lib/greeting.dart'];

  test('--set-exit-if-changed: an unused private -> exit 1', () async {
    final result = await runCli([...withPrivate, '--set-exit-if-changed']);
    check(
      result.exitCode,
      because: '${result.stdout}\n${result.stderr}',
    ).equals(1);
    check(result.stdout).isA<String>().contains('_danglingPrivate');
  });

  test('--set-exit-if-changed alone: public counts -> exit 1', () async {
    final result = await runCli([...publicOnly, '--set-exit-if-changed']);
    check(
      result.exitCode,
      because: '${result.stdout}\n${result.stderr}',
    ).equals(1);
  });

  group('CI', () {
    test('without it, findings are reported as text and exit 0', () async {
      final result = await runCli(publicOnly);
      check(
        result.exitCode,
        because: '${result.stdout}\n${result.stderr}',
      ).equals(0);
      check(result.stdout).isA<String>()
        ..contains('UnusedClass')
        ..doesNotContain('::warning');
    });

    test('--ci fails on findings, --no-set-exit-if-changed opts out', () async {
      final failing = await runCli([...publicOnly, '--ci']);
      check(
        failing.exitCode,
        because: '${failing.stdout}\n${failing.stderr}',
      ).equals(1);
      check(failing.stdout).isA<String>().doesNotContain('::warning');

      final reporting = await runCli([
        ...publicOnly,
        '--ci',
        '--no-set-exit-if-changed',
      ]);
      check(
        reporting.exitCode,
        because: '${reporting.stdout}\n${reporting.stderr}',
      ).equals(0);
    });

    const githubActions = {'GITHUB_ACTIONS': 'true'};

    test('GITHUB_ACTIONS turns on annotations and the exit code', () async {
      final result = await runCli(publicOnly, environment: githubActions);
      check(
        result.exitCode,
        because: '${result.stdout}\n${result.stderr}',
      ).equals(1);
      check(result.stdout).isA<String>()
        ..contains('::warning file=')
        ..contains('UnusedClass');
    });

    test('paths start at the checkout, wherever ciach runs from', () async {
      final result = await runCli(
        publicOnly,
        environment: {
          ...githubActions,
          'GITHUB_WORKSPACE': p.dirname(fixturePath),
        },
        workingDirectory: fixturePath,
      );
      check(
        result.stdout,
      ).isA<String>().contains('file=example/lib/orphans.dart,');
    });

    test('--no-ci keeps the local defaults on GitHub Actions', () async {
      final result = await runCli([
        ...publicOnly,
        '--no-ci',
      ], environment: githubActions);
      check(
        result.exitCode,
        because: '${result.stdout}\n${result.stderr}',
      ).equals(0);
      check(result.stdout).isA<String>().doesNotContain('::warning');
    });

    test('the log, on by default, says which service was detected', () async {
      const gitlab = {'GITLAB_CI': 'true'};
      final result = await runCli(publicOnly, environment: gitlab);
      check(
        result.exitCode,
        because: '${result.stdout}\n${result.stderr}',
      ).equals(1);
      // Verbose goes to stderr, the report to stdout.
      check(result.stderr).isA<String>()
        ..contains('On GitLab CI (GITLAB_CI is set)')
        ..contains('Settings for this run:');
      check(
        result.stdout,
      ).isA<String>().doesNotContain('Settings for this run:');

      final quiet = await runCli([
        ...publicOnly,
        '--no-verbose',
      ], environment: gitlab);
      check(quiet.stderr).isA<String>().doesNotContain('On GitLab CI');
    });
  });

  test('--analysis-root that does not exist -> usage error', () async {
    final result = await runCli([
      '--analysis-root',
      p.join(fixturePath, 'no', 'such', 'dir'),
    ]);
    check(
      result.exitCode,
      because: '${result.stdout}\n${result.stderr}',
    ).equals(2);
    check(result.stderr).isA<String>().contains('Analysis root does not exist');
  });

  test('--analysis-root below the analyzed path -> usage error', () async {
    // Narrowing would drop references rather than add them.
    final result = await runCli([
      '--analysis-root',
      p.join(fixturePath, 'lib'),
    ]);
    check(
      result.exitCode,
      because: '${result.stdout}\n${result.stderr}',
    ).equals(2);
    check(
      result.stderr,
    ).isA<String>().contains('must contain the analyzed path');
  });

  test('--analysis-root equal to the analyzed path is accepted', () async {
    final result = await runCli([
      ...publicOnly,
      '--analysis-root',
      fixturePath,
    ]);
    check(
      result.exitCode,
      because: '${result.stdout}\n${result.stderr}',
    ).equals(0);
    check(result.stdout).isA<String>().contains('UnusedClass');
  });
}
