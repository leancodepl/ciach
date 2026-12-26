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
  late String pkgs;
  late String core;

  setUp(() {
    final repository = createTempDir()
      ..write('.git/HEAD', '')
      ..write('pkgs/core/pubspec.yaml', 'name: core\n')
      ..write(
        'pkgs/core/.dart_tool/package_config.json',
        packageConfig({'core': '.'}),
      )
      ..write(
        'pkgs/core/analysis_options.yaml',
        'linter: {rules: [avoid_print]}\n',
      )
      ..write('pkgs/core/lib/core.dart', 'void used() {}\n')
      ..write('pkgs/core/lib/empty.dart', "import 'core.dart';\n")
      ..write('pkgs/app/pubspec.yaml', '''
name: app
dependencies:
  core: {path: ../core}
''');
    pkgs = p.join(p.normalize(repository.path), 'pkgs');
    core = p.join(pkgs, 'core');
  });

  test('without `--analysis-root`, names the packages that depend on it by `path:`, '
      'the analysis options that it rewrites and the empty files', () async {
    final lines = finderLog(.FINE);

    await Ciach(.new(rootPath: core)).run();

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
      Directory(core).write('lib/two.dart', '''
void first() {}
void second() {}
''');
      final lines = finderLog(.INFO);

      await Ciach(.new(rootPath: core)).run();

      // `lib/empty.dart` declares nothing, so it is done from the start. The
      // other two finish in any order.
      check(lines.where((line) => line.startsWith('['))).anyOf([
        .it()..deepEquals(['[2/3] lib/core.dart', '[3/3] lib/two.dart']),
        .it()..deepEquals(['[2/3] lib/two.dart', '[3/3] lib/core.dart']),
      ]);
    },
  );

  test(
    'with `--analysis-root`, names that root and no packages that depend on it',
    () async {
      final lines = finderLog(.FINE);

      await Ciach(.new(rootPath: core, analysisRootPath: pkgs)).run();

      check(lines)
        ..contains(
          'Analyzing within $pkgs: references outside the scanned path count.',
        )
        ..not(.it()..any(.it()..startsWith('Not counting uses in ')));
    },
  );
}
