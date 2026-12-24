/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:convert';
import 'dart:io';

import 'package:config/config.dart';

/// Runs the checks that CI runs on a pull request, in every package, and
/// exits with 1 when any of them fails. It runs the website checks only when
/// the branch changes `website/` or `pubspec.yaml`, as CI does.
///
/// Usage: `dart run tool/presubmit.dart [--base origin/main] [--pr N]`.
Future<void> main(List<String> args) async {
  final options = Configuration.resolve(options: _Option.values, args: args);
  final base = options.value(_Option.base);
  final pr = options.optionalValue(_Option.pr);
  final failures = <String>[
    ?await _sdkMismatch(),
    for (final step in <_Step>[
      ..._steps,
      .new('.', [
        'run',
        'tool/check_changelog.dart',
        '--base',
        base,
        if (pr != null) ...['--pr', '$pr'],
      ]),
      if (await _changesWebsite(base)) ..._websiteSteps,
    ])
      ?await _run(step),
  ];
  if (failures.isEmpty) {
    stdout.writeln('\nAll checks passed.');
    return;
  }
  stderr.writeln('\nFailed:');
  for (final failure in failures) {
    stderr.writeln('  $failure');
  }
  exit(1);
}

/// A `dart` command with [args], run in [directory].
final class _Step {
  const _Step(this.directory, this.args);

  final String directory;
  final List<String> args;
}

/// The steps of the `test` workflow. The analyzer also reads `website/` and
/// `tool/ciach_lints/`, so it needs their dependencies.
const _steps = <_Step>[
  .new('.', ['pub', 'get']),
  .new('website', ['pub', 'get']),
  .new('tool/ciach_lints', ['pub', 'get']),
  .new('.', ['analyze', '--fatal-infos', 'bin', 'lib', 'test', 'tool']),
  .new('example', ['analyze', '--fatal-infos']),
  .new('website', ['analyze', '--fatal-infos']),
  .new('.', ['test']),
  .new('tool/ciach_lints', ['test']),
  .new('.', ['format', '--set-exit-if-changed', '.']),
  .new('.', ['run', 'ciach', '--set-exit-if-changed']),
];

/// The steps of the `Website checks` workflow that [_steps] doesn't have.
const _websiteSteps = <_Step>[
  .new('website', ['format', '--set-exit-if-changed', '.']),
  .new('website', ['test']),
];

enum _Option<V> implements OptionDefinition<V> {
  base(
    StringOption(
      argName: 'base',
      defaultsTo: 'origin/main',
      helpText: 'The branch that the pull request merges into.',
    ),
  ),
  pr(
    IntOption(
      argName: 'pr',
      helpText: 'The pull request that the new changelog entries link.',
    ),
  );

  const _Option(this.option);

  @override
  final ConfigOptionBase<V> option;
}

/// Runs [step], and returns its command when it fails.
Future<String?> _run(_Step step) async {
  final command = '(cd ${step.directory} && dart ${step.args.join(' ')})';
  stdout.writeln('\n\$ $command');
  final process = await Process.start(
    Platform.resolvedExecutable,
    step.args,
    workingDirectory: step.directory,
    mode: .inheritStdio,
  );
  return await process.exitCode == 0 ? null : command;
}

/// A message when the running SDK is not on the line of the latest stable Dart,
/// which CI installs, since another line can format and analyze differently.
Future<String?> _sdkMismatch() async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      .https(
        'storage.googleapis.com',
        'dart-archive/channels/stable/release/latest/VERSION',
      ),
    );
    final body = await utf8.decodeStream(await request.close());
    final latest = (jsonDecode(body) as Map)['version'] as String;
    final line = latest.substring(0, latest.lastIndexOf('.') + 1);
    return Platform.version.startsWith(line)
        ? null
        : 'The SDK is ${Platform.version.split(' ').first}; CI uses $latest.';
  } finally {
    client.close();
  }
}

/// Whether the branch, with its uncommitted changes, changes a file that
/// CI's website checks watch.
Future<bool> _changesWebsite(String base) async {
  final mergeBase = await Process.run('git', ['merge-base', base, 'HEAD']);
  final changed = await Process.run('git', [
    'diff',
    '--name-only',
    (mergeBase.stdout as String).trim(),
  ]);
  final untracked = await Process.run('git', [
    'ls-files',
    '--others',
    '--exclude-standard',
  ]);
  return '${changed.stdout}${untracked.stdout}'
      .split('\n')
      .any((path) => path.startsWith('website/') || path == 'pubspec.yaml');
}
