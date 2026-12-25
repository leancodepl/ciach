import 'dart:io';

import 'package:ciach/src/workspace/packages.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/package_config.dart';

void main() {
  late Directory root;

  void write(String path, String contents) => File(p.join(root.path, path))
    ..createSync(recursive: true)
    ..writeAsStringSync(contents);

  String path(String relative) => p.normalize(p.join(root.path, relative));

  setUp(() {
    root = .systemTemp.createTempSync('ciach_packages_');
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

  tearDown(() => root.deleteSync(recursive: true));

  test(
    '`dartFilesUnder` leaves out a directory outside the scanned path that cannot be listed',
    () {
      write('pkgs/app/lib/app.dart', '');
      write('data/secret.dart', '');
      // Without the permission to read it. The superuser can list it anyway.
      Process.runSync('chmod', ['000', path('data')]);
      addTearDown(() => Process.runSync('chmod', ['755', path('data')]));

      expect(
        dartFilesUnder(rootPath: path('pkgs/app'), analysisRoot: root.path),
        contains(path('pkgs/app/lib/app.dart')),
      );
    },
  );

  group('PackageResolver.resolve', () {
    const from = 'pkgs/app/lib/app.dart';

    test('resolves a package: URI through the nearest config above', () {
      expect(
        PackageResolver().resolve('package:core/src/a.dart', path(from)),
        path('pkgs/core/lib/src/a.dart'),
      );
    });

    test('prefers a nested package own config', () {
      expect(
        PackageResolver().resolve(
          'package:example/e.dart',
          path('pkgs/app/example/bin/main.dart'),
        ),
        path('pkgs/app/example/lib/e.dart'),
      );
    });

    test('a package the config does not list is unknown', () {
      expect(
        PackageResolver().resolve('package:mystery/a.dart', path(from)),
        unknownPackage,
      );
    });

    test('without any config, every package is unknown', () {
      final outside = Directory.systemTemp.createTempSync('ciach_no_config_');
      addTearDown(() => outside.deleteSync(recursive: true));
      expect(
        PackageResolver().resolve(
          'package:app/app.dart',
          p.join(outside.path, 'lib', 'a.dart'),
        ),
        unknownPackage,
      );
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

      expect({
        for (final scanned in expected.keys)
          scanned: p.relative(
            defaultAnalysisRoot(path(scanned)),
            from: root.path,
          ),
      }, expected);
    });

    test('is the scanned path for a directory that is in no package', () {
      final outside = Directory.systemTemp.createTempSync('ciach_no_package_');
      addTearDown(() => outside.deleteSync(recursive: true));
      File(p.join(outside.path, 'a', 'pubspec.yaml'))
        ..createSync(recursive: true)
        ..writeAsStringSync('name: a\n');

      expect(defaultAnalysisRoot(outside.path), outside.path);
    });

    test(
      'is the scanned path for a member without a package config above it',
      () {
        final outside = Directory.systemTemp.createTempSync('ciach_no_config_');
        addTearDown(() => outside.deleteSync(recursive: true));
        File(
          p.join(outside.path, 'pubspec.yaml'),
        ).writeAsStringSync('name: lost\nresolution: workspace\n');

        expect(defaultAnalysisRoot(outside.path), outside.path);
      },
    );
  });
}
