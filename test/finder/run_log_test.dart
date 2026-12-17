/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:ciach/src/finder.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/finder_log.dart';
import '../support/package_config.dart';

/// What `--verbose` says about the setup of a run.
void main() {
  late String repository;
  late String core;

  void write(String path, String contents) =>
      File(p.join(repository, p.joinAll(p.posix.split(path))))
        ..createSync(recursive: true)
        ..writeAsStringSync(contents);

  setUp(() {
    repository = p.normalize(
      Directory.systemTemp.createTempSync('ciach_run_log_').path,
    );
    addTearDown(() => Directory(repository).deleteSync(recursive: true));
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
    expect(
      lines,
      containsAll([
        notCounting,
        'Analyzing without lint rules and analyzer plugins.',
        'Found 1 empty file: lib/empty.dart.',
      ]),
    );
    expect(lines, isNot(contains(startsWith('Analyzing within '))));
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
      expect(progress.map((line) => line.done), ['2', '3']);
      expect(progress.map((line) => line.total), ['3', '3']);
      expect(progress.map((line) => line.path).toSet(), {
        'lib/core.dart',
        'lib/two.dart',
      });
    },
  );

  test(
    'with `--analysis-root`, names that root and no packages that depend on it',
    () async {
      final lines = finderLog(.FINE);
      final pkgs = p.join(repository, 'pkgs');

      await Ciach(.new(rootPath: core, analysisRootPath: pkgs)).run();

      expect(
        lines,
        contains(
          'Analyzing within $pkgs: references outside the scanned package count.',
        ),
      );
      expect(lines, isNot(contains(startsWith('Not counting uses in '))));
    },
  );
}
