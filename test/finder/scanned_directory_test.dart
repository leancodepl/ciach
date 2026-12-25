/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/finder.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/project_config/project_config.dart';
import 'package:ciach/src/remove/remover.dart';
import 'package:ciach/src/workspace/file_discovery.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/temp_package.dart';
import '../support/unlistable.dart';

/// Tests scans of a directory in a package, such as `ciach lib`.
void main() {
  const core = {
    'lib/core.dart': '''
void usedByApp() {}

void deadEverywhere() {}
''',
  };

  Future<Set<String>> unusedIn(FinderOptions options) async => {
    for (final finding in (await Ciach(options).run()).unused) finding.name,
  };

  test(
    'a scan of a directory in a package counts the uses in the whole '
    'package, but reports and removes only what is in the directory',
    () async {
      const main = '''
import 'package:core/core.dart';

void main() => usedInBin();
void deadInBin() {}
''';
      final package = writeTempPackage('core', {
        'lib/core.dart': '''
void usedInBin() {}
void usedInTest() {}
void usedInExample() {}
void dead() {}
''',
        'bin/main.dart': main,
        'test/core_test.dart': '''
import 'package:core/core.dart';

void main() => usedInTest();
''',
        'example/main.dart': '''
import 'package:core/core.dart';

void main() => usedInExample();
''',
      });
      final libPath = p.join(package.path, 'lib');

      final result = await Ciach(.new(rootPath: libPath)).run();
      removeDeclarations(result.unused, libPath);

      check({
        for (final finding in result.unused) (finding.filePath, finding.name),
      }).deepEquals({('core.dart', 'dead')});
      check(File(p.join(libPath, 'core.dart')).readAsStringSync()).equals('''
void usedInBin() {}
void usedInTest() {}
void usedInExample() {}
''');
      check(
        File(p.join(package.path, 'bin', 'main.dart')).readAsStringSync(),
      ).equals(main);
    },
  );

  test(
    'the uses in the dot directories of the package count when a directory in it is scanned',
    () async {
      final package = writeTempPackage('core', {
        ...core,
        '.github/scripts/helpers.dart': '''
void usedInGenerated() {}
void usedInIgnored() {}
void deadHelper() {}
''',
        '.github/scripts/run.g.dart': '''
import 'package:core/core.dart';
import 'helpers.dart';

void main() {
  usedByApp();
  usedInGenerated();
}
''',
        '.github/scripts/ignored.dart': '''
// ciach:ignore-file
import 'helpers.dart';

void main() => usedInIgnored();
''',
      });

      check({
        for (final directory in ['lib', '.github', '.github/scripts'])
          directory: await unusedIn(
            .new(rootPath: p.join(package.path, directory)),
          ),
      }).deepEquals({
        'lib': {'deadEverywhere'},
        '.github': {'deadHelper'},
        '.github/scripts': {'deadHelper'},
      });
    },
  );

  test(
    'the exclude globs apply to the dot directories outside the scanned directory',
    () async {
      final package = writeTempPackage('core', {
        ...core,
        '.sdk/tool.dart': '''
import 'package:core/core.dart';

void main() => usedByApp();
''',
      });

      Future<Set<String>> scan({List<String> exclude = const []}) => unusedIn(
        .new(
          rootPath: p.join(package.path, 'lib'),
          globRootPath: package.path,
          excludeGlobs: exclude,
        ),
      );

      check(await scan()).deepEquals({'deadEverywhere'});
      check(
        await scan(exclude: ['.sdk/**']),
      ).deepEquals({'usedByApp', 'deadEverywhere'});
    },
  );

  test('`**` in a scan of a dot directory does not name the ones in it', () {
    final package = writeTempPackage('core', {
      '.github/a.dart': '',
      '.github/.cache/b.dart': '',
    });

    check({
      for (final glob in ['.github/**', '.github/.cache/**'])
        glob: [
          for (final path in discoverDartFilesSplit(
            .new(
              rootPath: p.join(package.path, '.github'),
              globRootPath: package.path,
              includeGlobs: [glob],
            ),
          ).candidates)
            p.relative(path, from: package.path),
        ],
    }).deepEquals({
      '.github/**': ['.github/a.dart'],
      '.github/.cache/**': ['.github/.cache/b.dart'],
    });
  });

  test(
    'the project config of a scanned directory is read when a scan of the package skips the directory',
    () {
      final package = writeTempPackage('core', {
        'build/plugin/pubspec.yaml': '''
name: plugin
flutter: {plugin: {platforms: {linux: {dartPluginClass: PluginLinux}}}}
''',
        'build/plugin/lib/plugin.dart': '',
      });

      final config = ProjectConfig.read(
        package.path,
        scannedPath: p.join(package.path, 'build'),
      );

      check(
        config.entryPoints.single.files,
      ).deepEquals(['build/plugin/lib/**']);
    },
  );

  test(
    'a directory outside the scanned directory that cannot be listed is left out',
    () {
      final package = writeTempPackage('core', {...core, 'data/file.dart': ''});

      final config = withUnlistable(
        p.join(package.path, 'data'),
        () => ProjectConfig.read(
          package.path,
          scannedPath: p.join(package.path, 'lib'),
        ),
      );

      check(config.entryPoints).isEmpty;
    },
  );
}
