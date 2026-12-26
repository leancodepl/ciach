import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/package_config.dart';
import '../support/temp_dir.dart';

void main() {
  late Directory root;

  void write(String path, String contents) => root.write(path, contents);

  String path(String relative) => p.normalize(p.join(root.path, relative));

  setUp(() {
    root = createTempDir();
    // A pub workspace: one config at its root, for both members.
    write(
      '.dart_tool/package_config.json',
      packageConfig({'app': 'pkgs/app', 'core': 'pkgs/core'}),
    );
    // A package with its own config, nested in the workspace.
    write(
      'pkgs/app/example/.dart_tool/package_config.json',
      packageConfig({'example': '.', 'app': '..'}),
    );
  });

  test(
    '`dartFilesUnder` leaves out a directory outside the scanned path that cannot be listed',
    () {
      write('pkgs/app/lib/app.dart', '');
      write('data/secret.dart', '');
      // Without the permission to read it. The superuser can list it anyway.
      Process.runSync('chmod', ['000', path('data')]);
      addTearDown(() => Process.runSync('chmod', ['755', path('data')]));

      check(
        dartFilesUnder(rootPath: path('pkgs/app'), analysisRoot: root.path),
      ).contains(path('pkgs/app/lib/app.dart'));
    },
  );

  group('PackageResolver.resolve', () {
    const from = 'pkgs/app/lib/app.dart';

    test('resolves a package: URI through the nearest config above', () {
      check(
        PackageResolver().resolve('package:core/src/a.dart', path(from)),
      ).equals(path('pkgs/core/lib/src/a.dart'));
    });

    test('prefers a nested package own config', () {
      check(
        PackageResolver().resolve(
          'package:example/e.dart',
          path('pkgs/app/example/bin/main.dart'),
        ),
      ).equals(path('pkgs/app/example/lib/e.dart'));
    });

    test('a package the config does not list is unknown', () {
      check(
        PackageResolver().resolve('package:mystery/a.dart', path(from)),
      ).equals(unknownPackage);
    });

    test('without any config, every package is unknown', () {
      final outside = createTempDir();
      check(
        PackageResolver().resolve(
          'package:app/app.dart',
          p.join(outside.path, 'lib', 'a.dart'),
        ),
      ).equals(unknownPackage);
    });
  });

  group('defaultAnalysisRoot', () {
    setUp(() {
      write(
        '.dart_tool/package_config.json',
        packageConfig({
          'ws': '.',
          'app': 'pkgs/app',
          'core': 'pkgs/core',
          'mid': 'mid',
          'inner': 'mid/inner',
        }),
      );
      write('pubspec.yaml', 'name: ws\nworkspace: [pkgs/app, mid]\n');
      write('pkgs/app/pubspec.yaml', 'name: app\nresolution: workspace\n');
      write('pkgs/app/lib/app.dart', '');
      write('pkgs/app/example/pubspec.yaml', 'name: example\n');
      write('mid/pubspec.yaml', '''
name: mid
resolution: workspace
workspace: [inner]
''');
      write('mid/inner/pubspec.yaml', 'name: inner\nresolution: workspace\n');
      // A member that the package config doesn't list.
      write('pkgs/new/pubspec.yaml', 'name: new\nresolution: workspace\n');
      // A package that the workspace's config lists, but no member.
      write('pkgs/core/pubspec.yaml', 'name: core\n');
      write('pkgs/core/lib/src/core.dart', '');
      write('pkgs/app/example/lib/example.dart', '');
    });

    test('is the root of the outermost workspace for its members and the '
        'directories in and above them, and the package root otherwise', () {
      const expected = {
        '.': '.',
        'pkgs/app': '.',
        'pkgs/app/lib': '.',
        'pkgs': '.',
        'mid': '.',
        'mid/inner': '.',
        'pkgs/app/example': 'pkgs/app/example',
        'pkgs/new': 'pkgs/new',
        'pkgs/core': 'pkgs/core',
        'pkgs/core/lib/src': 'pkgs/core',
        'pkgs/app/example/lib': 'pkgs/app/example',
      };

      check({
        for (final scanned in expected.keys)
          scanned: p.relative(
            defaultAnalysisRoot(path(scanned)),
            from: root.path,
          ),
      }).deepEquals(expected);
    });

    test('is the scanned path for a directory that is in no package', () {
      final outside = createTempDir()..write('a/pubspec.yaml', 'name: a\n');

      check(defaultAnalysisRoot(outside.path)).equals(outside.path);
    });

    test(
      'is the scanned path for a member without a package config above it',
      () {
        final outside = createTempDir()
          ..write('pubspec.yaml', 'name: lost\nresolution: workspace\n');

        check(defaultAnalysisRoot(outside.path)).equals(outside.path);
      },
    );
  });
}
