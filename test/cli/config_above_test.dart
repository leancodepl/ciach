/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/cli/config.dart';
import 'package:ciach/src/cli/options.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Tests the `ciach.yaml` that ciach finds above the scanned directory.
void main() {
  late Directory package;

  setUp(() => package = .systemTemp.createTempSync('ciach_config_above_'));

  tearDown(() => package.deleteSync(recursive: true));

  void write(String path, String contents) => File(p.join(package.path, path))
    ..createSync(recursive: true)
    ..writeAsStringSync(contents);

  test(
    'takes the nearest ciach.yaml above a directory in a package, up to the package root',
    () {
      final member = p.join(package.path, 'member');
      Directory(p.join(member, 'lib', 'src')).createSync(recursive: true);
      Directory(p.join(member, 'test')).createSync();
      write('pubspec.yaml', 'name: root\nworkspace: [member]\n');
      write('ciach.yaml', 'format: github');
      write('member/pubspec.yaml', 'name: member\nresolution: workspace\n');
      ConfigFile load(String directory) =>
          .load(projectDir: p.join(member, directory));

      // The file of the workspace root is not read for a member.
      expect(load('.').path, isNull);
      expect(load('lib/src').path, isNull);

      write('member/ciach.yaml', 'format: json');
      write('member/lib/ciach.yaml', 'public: false');

      expect(load('test').settings, {'format': 'json'});
      expect(load('test').directoryAbove, member);
      // The nearest file is not merged with the one of the package.
      expect(load('lib/src').settings, {'public': false});
      expect(load('lib/src').directoryAbove, p.join(member, 'lib'));
      expect(load('lib').directoryAbove, isNull);
    },
  );

  test(
    'the globs and paths of a file above the scanned directory are relative to that file',
    () {
      final lib = p.join(package.path, 'lib', 'src');
      Directory(lib).createSync(recursive: true);
      write('pubspec.yaml', 'name: app\n');
      write('ciach.yaml', '''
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
      expect(fromFile.rootPath, lib);
      expect(fromFile.globRootPath, package.path);
      expect(fromFile.includeGlobs, ['lib/**']);
      expect(fromFile.excludeGlobs, ['lib/old/**']);
      expect(fromFile.exportedPackages, ['.']);
      expect(fromFile.entryPoints.single.files, ['lib/*.dart']);
      // `..` from the working directory and from the file.
      expect(
        fromFile.analysisRootPath,
        commonAncestor([p.dirname(p.current), p.dirname(package.path)]),
      );
      final fromCommandLine = options([
        lib,
        '--exclude=old/**',
        '--exported-packages=**',
        '--exported-packages=nested',
        '--exported-packages=../..',
      ]);
      expect(fromCommandLine.includeGlobs, ['lib/**']);
      expect(fromCommandLine.excludeGlobs, ['lib/src/old/**']);
      expect(fromCommandLine.exportedPackages, [
        'lib/src/**',
        '.',
        'lib/src/nested',
        '.',
      ]);

      // The user named another path to scan than the file, whose globs stay
      // relative to its own path.
      write('ciach.yaml', "path: lib\nexclude: ['old/**']\n");
      expect(options([]).rootPath, p.current);
      expect(options([lib]).excludeGlobs, ['lib/old/**']);
    },
  );
}
