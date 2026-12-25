/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:ciach/src/finder.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/project_config/project_config.dart';
import 'package:ciach/src/remove/remover.dart';
import 'package:ciach/src/workspace/file_discovery.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/temp_package.dart';
import '../support/unlistable.dart';

/// Tests scans of a directory in a package, such as `ciach lib`.
void main() {
  late Directory package;

  void write(String path, String contents) => File(p.join(package.path, path))
    ..createSync(recursive: true)
    ..writeAsStringSync(contents);

  setUp(
    () => package = writeTempPackage('core', {
      'lib/core.dart': '''
void usedByApp() {}

void deadEverywhere() {}
''',
    }),
  );

  Set<String> namesOf(FinderResult result) => {
    for (final decl in result.unused) decl.name,
  };

  test(
    'a scan of a directory in a package counts the uses in the whole '
    'package, but reports and removes only what is in the directory',
    () async {
      write('lib/core.dart', '''
void usedInBin() {}
void usedInTest() {}
void usedInExample() {}
void dead() {}
''');
      const main = '''
import 'package:core/core.dart';

void main() => usedInBin();
void deadInBin() {}
''';
      write('bin/main.dart', main);
      write('test/core_test.dart', '''
import 'package:core/core.dart';

void main() => usedInTest();
''');
      write('example/main.dart', '''
import 'package:core/core.dart';

void main() => usedInExample();
''');
      final libPath = p.join(package.path, 'lib');

      final result = await Ciach(.new(rootPath: libPath)).run();
      removeDeclarations(result.unused, libPath);

      expect(
        {for (final finding in result.unused) (finding.filePath, finding.name)},
        {('core.dart', 'dead')},
      );
      expect(File(p.join(libPath, 'core.dart')).readAsStringSync(), '''
void usedInBin() {}
void usedInTest() {}
void usedInExample() {}
''');
      expect(
        File(p.join(package.path, 'bin', 'main.dart')).readAsStringSync(),
        main,
      );
    },
  );

  test(
    'the uses in the dot directories of the package count when a directory in it is scanned',
    () async {
      write('.github/scripts/helpers.dart', '''
void usedInGenerated() {}
void usedInIgnored() {}
void deadHelper() {}
''');
      write('.github/scripts/run.g.dart', '''
import 'package:core/core.dart';
import 'helpers.dart';

void main() {
  usedByApp();
  usedInGenerated();
}
''');
      write('.github/scripts/ignored.dart', '''
// ciach:ignore-file
import 'helpers.dart';

void main() => usedInIgnored();
''');

      Future<Set<String>> scan(String directory) async => namesOf(
        await Ciach(.new(rootPath: p.join(package.path, directory))).run(),
      );

      expect(await scan('lib'), {'deadEverywhere'});
      expect(await scan('.github'), {'deadHelper'});
      expect(await scan('.github/scripts'), {'deadHelper'});
    },
  );

  test('the exclude globs apply to the dot directories outside it', () async {
    write('.sdk/tool.dart', '''
import 'package:core/core.dart';

void main() => usedByApp();
''');

    Future<Set<String>> scan({List<String> exclude = const []}) async =>
        namesOf(
          await Ciach(
            .new(
              rootPath: p.join(package.path, 'lib'),
              globRootPath: package.path,
              excludeGlobs: exclude,
            ),
          ).run(),
        );

    expect(await scan(), {'deadEverywhere'});
    expect(await scan(exclude: ['.sdk/**']), {'usedByApp', 'deadEverywhere'});
  });

  test('`**` in a scan of a dot directory does not name the ones in it', () {
    write('.github/a.dart', '');
    write('.github/.cache/b.dart', '');
    List<String> candidates(String include) => [
      for (final path in discoverDartFilesSplit(
        .new(
          rootPath: p.join(package.path, '.github'),
          globRootPath: package.path,
          includeGlobs: [include],
        ),
      ).candidates)
        p.relative(path, from: package.path),
    ];

    expect(candidates('.github/**'), ['.github/a.dart']);
    expect(candidates('.github/.cache/**'), ['.github/.cache/b.dart']);
  });

  test(
    'its project config is read in a directory that a scan of the package skips',
    () {
      write('build/plugin/pubspec.yaml', '''
name: plugin
flutter: {plugin: {platforms: {linux: {dartPluginClass: PluginLinux}}}}
''');
      write('build/plugin/lib/plugin.dart', '');

      final config = ProjectConfig.read(
        package.path,
        scannedPath: p.join(package.path, 'build'),
      );

      expect(config.entryPoints.single.files, ['build/plugin/lib/**']);
    },
  );

  test('a directory outside it that cannot be listed is left out', () {
    write('data/file.dart', '');
    final lib = p.join(package.path, 'lib');

    withUnlistable(
      p.join(package.path, 'data'),
      () => expect(
        ProjectConfig.read(package.path, scannedPath: lib).entryPoints,
        isEmpty,
      ),
    );
  });
}
