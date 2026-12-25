/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/finder.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/finder_log.dart';
import '../support/package_config.dart';
import '../support/temp_dir.dart';

/// What `--verbose` says about the setup of a run.
void main() {
  late String repository;
  late String core;

  void write(String path, String contents) =>
      Directory(repository).write(path, contents);

  setUp(() {
    repository = p.normalize(createTempDir().path);
    core = p.join(repository, 'pkgs', 'core');
    Directory(p.join(repository, '.git')).createSync();
    write('pkgs/core/pubspec.yaml', 'name: core\n');
    write(
      'pkgs/core/.dart_tool/package_config.json',
      packageConfig({'core': '.'}),
    );
    write(
      'pkgs/core/analysis_options.yaml',
      'linter: {rules: [avoid_print]}\n',
    );
    write('pkgs/core/lib/core.dart', 'void used() {}\n');
    write('pkgs/core/lib/empty.dart', "import 'core.dart';\n");
    write('pkgs/app/pubspec.yaml', '''
name: app
dependencies:
  core: {path: ../core}
''');
  });

  test('without `--analysis-root`, names the packages that depend on it by `path:`, '
      'the analysis options that it rewrites and the empty files', () async {
    final lines = finderLog(.FINE);

    await Ciach(.new(rootPath: core)).run();

    final pkgs = p.join(repository, 'pkgs');
    final notCounting =
        'Not counting uses in ${p.relative(p.join(pkgs, 'app'))}, which depend on this package by `path:`: '
        '`--analysis-root ${p.relative(pkgs)}` counts them, `--analysis-root ${p.relative(core)}` silences this.';
    check(lines)
      ..contains(notCounting)
      ..contains('Analyzing without lint rules and analyzer plugins.')
      ..contains('Found 1 empty file: lib/empty.dart.')
      ..not(.it()..any(.it()..startsWith('Analyzing within ')));
  });

  test(
    'counts a file as done once the references of all its declarations are in',
    () async {
      write('pkgs/core/lib/two.dart', '''
void first() {}
void second() {}
''');
      final lines = finderLog(.INFO);

      await Ciach(.new(rootPath: core)).run();

      final progress = [
        for (final line in lines)
          if (RegExp(
                r'^\[(?<done>\d+)/(?<total>\d+)\] (?<path>.+)$',
              ).firstMatch(line)
              case final match?)
            (
              done: match.namedGroup('done'),
              total: match.namedGroup('total'),
              path: match.namedGroup('path'),
            ),
      ];
      // `lib/empty.dart` declares nothing, so it is done from the start.
      check(progress)
        ..has('done', (l) => l.map((line) => line.done)).deepEquals(['2', '3'])
        ..has(
          'total',
          (l) => l.map((line) => line.total),
        ).deepEquals(['3', '3'])
        ..has(
          'paths.toSet()',
          (l) => l.map((line) => line.path).toSet(),
        ).deepEquals({'lib/core.dart', 'lib/two.dart'});
    },
  );

  test(
    'with `--analysis-root`, names that root and no packages that depend on it',
    () async {
      final lines = finderLog(.FINE);
      final pkgs = p.join(repository, 'pkgs');

      await Ciach(.new(rootPath: core, analysisRootPath: pkgs)).run();

      check(lines)
        ..contains(
          'Analyzing within $pkgs: references outside the scanned package count.',
        )
        ..not(.it()..any(.it()..startsWith('Not counting uses in ')));
    },
  );
}
