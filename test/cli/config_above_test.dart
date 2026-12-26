/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/cli/config.dart';
import 'package:ciach/src/cli/options.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/temp_dir.dart';

/// Tests the `ciach.yaml` that ciach finds above the scanned directory.
void main() {
  test(
    'takes the nearest ciach.yaml above a directory in a package, up to the package root',
    () {
      final package = createTempDir();
      final member = p.join(package.path, 'member');
      Directory(p.join(member, 'lib', 'src')).createSync(recursive: true);
      Directory(p.join(member, 'test')).createSync();
      package
        ..write('pubspec.yaml', 'name: root\nworkspace: [member]\n')
        ..write('ciach.yaml', 'format: github')
        ..write('member/pubspec.yaml', 'name: member\nresolution: workspace\n');
      ConfigFile load(String directory) =>
          .load(projectDir: p.join(member, directory));

      // The file of the workspace root is not read for a member.
      check(load('.')).path.isNull;
      check(load('lib/src')).path.isNull;

      package
        ..write('member/ciach.yaml', 'format: json')
        ..write('member/lib/ciach.yaml', 'public: false');

      check(load('test'))
        ..settings.deepEquals({'format': 'json'})
        ..directoryAbove.equals(member);
      // The nearest file is not merged with the one of the package.
      check(load('lib/src'))
        ..settings.deepEquals({'public': false})
        ..directoryAbove.equals(p.join(member, 'lib'));
      check(load('lib')).directoryAbove.isNull;
    },
  );

  test(
    'the globs and paths of a file above the scanned directory are relative to that file',
    () {
      final package = createTempDir();
      final lib = p.join(package.path, 'lib', 'src');
      Directory(lib).createSync(recursive: true);
      package
        ..write('pubspec.yaml', 'name: app\n')
        ..write('ciach.yaml', '''
include: ['lib/**']
exclude: ['lib/old/**']
exported-packages: ['.']
entry-points: [{name: bootstrap, glob: 'lib/*.dart'}]
analysis-root: ..
''');
      FinderOptions options(List<String> arguments) {
        final config = ConfigFile.load(projectDir: lib);
        return resolveOptions(
          resolveConfiguration(['--no-project-config', ...arguments], config),
          progressDefault: false,
          detectedCi: null,
          configDirectory: config.globDirectory,
        ).finderOptions();
      }

      final fromFile = options([lib]);
      check(fromFile)
        ..has('rootPath', (f) => f.rootPath).equals(lib)
        ..has('globRootPath', (f) => f.globRootPath).equals(package.path)
        ..has('includeGlobs', (f) => f.includeGlobs).deepEquals(['lib/**'])
        ..has('excludeGlobs', (f) => f.excludeGlobs).deepEquals(['lib/old/**'])
        ..has('exportedPackages', (f) => f.exportedPackages).deepEquals(['.'])
        ..has(
          'entryPoints.single.files',
          (f) => f.entryPoints.single.files,
        ).deepEquals(['lib/*.dart'])
        // `..` from the working directory and from the file.
        ..has('analysisRootPath', (f) => f.analysisRootPath).equals(
          commonAncestor([p.dirname(p.current), p.dirname(package.path)]),
        );
      final fromCommandLine = options([
        lib,
        '--exclude=old/**',
        '--exported-packages=**',
        '--exported-packages=nested',
        '--exported-packages=../..',
      ]);
      check(fromCommandLine)
        ..has('includeGlobs', (f) => f.includeGlobs).deepEquals(['lib/**'])
        ..has(
          'excludeGlobs',
          (f) => f.excludeGlobs,
        ).deepEquals(['lib/src/old/**'])
        ..has(
          'exportedPackages',
          (f) => f.exportedPackages,
        ).deepEquals(['lib/src/**', '.', 'lib/src/nested', '.']);

      // The user named another path to scan than the file, whose globs stay
      // relative to its own path.
      package.write('ciach.yaml', "path: lib\nexclude: ['old/**']\n");
      check(options([]).rootPath).equals(p.current);
      check(options([lib]).excludeGlobs).deepEquals(['lib/old/**']);
    },
  );
}
