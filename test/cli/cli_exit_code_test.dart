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
import '../support/example_package.dart';

void main() {
  late String ciachKernel;

  setUpAll(() async {
    ciachKernel = await compileCiachKernel();
    await resolveExample();
  });

  /// Runs ciach on `example/`, and returns a check of the result. The variable
  /// of every CI service is blank unless [environment] sets it, so that the
  /// service that runs the tests makes no difference.
  Future<Subject<ProcessResult>> checkCli(
    List<String> args, {
    Map<String, String> environment = const {},
    String? workingDirectory,
  }) async {
    final result = await Process.run(
      Platform.resolvedExecutable,
      [ciachKernel, examplePath, '--no-progress', ...args],
      workingDirectory: workingDirectory,
      environment: {
        for (final runner in CiRunner.values) ...{
          runner.variable: '',
          ?runner.checkoutVariable: '',
        },
        ...environment,
      },
    );
    return checkProcess(result);
  }

  // orphans.dart: unused public only; greeting.dart: also an unused private one.
  const publicOnly = ['--include', 'lib/orphans.dart'];
  const withPrivate = ['--include', 'lib/greeting.dart'];

  test('--set-exit-if-changed: an unused private -> exit 1', () async {
    (await checkCli([...withPrivate, '--set-exit-if-changed']))
      ..exitCode.equals(1)
      ..stdout.contains('_danglingPrivate');
  });

  test('--set-exit-if-changed alone: public counts -> exit 1', () async {
    (await checkCli([
      ...publicOnly,
      '--set-exit-if-changed',
    ])).exitCode.equals(1);
  });

  group('CI', () {
    test('without it, findings are reported as text and exit 0', () async {
      (await checkCli(publicOnly))
        ..exitCode.equals(0)
        ..stdout.which(
          .it()
            ..contains('UnusedClass')
            ..doesNotContain('::warning'),
        );
    });

    test('--ci fails on findings, --no-set-exit-if-changed opts out', () async {
      (await checkCli([...publicOnly, '--ci']))
        ..exitCode.equals(1)
        ..stdout.doesNotContain('::warning');

      (await checkCli([
        ...publicOnly,
        '--ci',
        '--no-set-exit-if-changed',
      ])).exitCode.equals(0);
    });

    const githubActions = {'GITHUB_ACTIONS': 'true'};

    test('GITHUB_ACTIONS turns on annotations and the exit code', () async {
      (await checkCli(publicOnly, environment: githubActions))
        ..exitCode.equals(1)
        ..stdout.which(
          .it()
            ..contains('::warning file=')
            ..contains('UnusedClass'),
        );
    });

    test('paths start at the checkout, wherever ciach runs from', () async {
      (await checkCli(
        publicOnly,
        environment: {
          ...githubActions,
          'GITHUB_WORKSPACE': p.dirname(examplePath),
        },
        workingDirectory: examplePath,
      )).stdout.contains('file=example/lib/orphans.dart,');
    });

    test('--no-ci keeps the local defaults on GitHub Actions', () async {
      (await checkCli([...publicOnly, '--no-ci'], environment: githubActions))
        ..exitCode.equals(0)
        ..stdout.doesNotContain('::warning');
    });

    test('the log, on by default, says which service was detected', () async {
      const gitlab = {'GITLAB_CI': 'true'};
      (await checkCli(publicOnly, environment: gitlab))
        ..exitCode.equals(1)
        // Verbose goes to stderr, the report to stdout.
        ..stderr.which(
          .it()
            ..contains('On GitLab CI (GITLAB_CI is set)')
            ..contains('Settings for this run:'),
        )
        ..stdout.doesNotContain('Settings for this run:');

      (await checkCli([
        ...publicOnly,
        '--no-verbose',
      ], environment: gitlab)).stderr.doesNotContain('On GitLab CI');
    });
  });

  test('--analysis-root that does not exist -> usage error', () async {
    (await checkCli([
        '--analysis-root',
        p.join(examplePath, 'no', 'such', 'dir'),
      ]))
      ..exitCode.equals(2)
      ..stderr.contains('Analysis root does not exist');
  });

  test('--analysis-root below the analyzed path -> usage error', () async {
    // Narrowing would drop references rather than add them.
    (await checkCli(['--analysis-root', p.join(examplePath, 'lib')]))
      ..exitCode.equals(2)
      ..stderr.contains('must contain the analyzed path');
  });

  test('--analysis-root equal to the analyzed path is accepted', () async {
    (await checkCli([...publicOnly, '--analysis-root', examplePath]))
      ..exitCode.equals(0)
      ..stdout.contains('UnusedClass');
  });
}
