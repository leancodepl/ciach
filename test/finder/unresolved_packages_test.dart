import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/package_config.dart';
import '../support/temp_dir.dart';

void main() {
  late Directory root;

  void write(String path, String contents) => root.write(path, contents);

  setUp(() {
    root = createTempDir();
    write('pubspec.yaml', 'name: app\n');
    write('.dart_tool/package_config.json', packageConfig({'app': '.'}));
    write('lib/a.dart', 'void a() {}\n');
    write('packages/ds/pubspec.yaml', 'name: ds\n');
    write('packages/ds/test/helpers.dart', 'void helper() {}\n');
  });

  test('throws before analysis when a scanned package is unresolved', () {
    check(
      Ciach(.new(rootPath: root.path)).run(),
    ).throws<UnresolvedPackagesException>(
      .it()..has('packages', (e) => e.packages).deepEquals(['packages/ds']),
    );
  });

  test(
    'throws when the package that the scanned directory is in is unresolved',
    () {
      check(
        Ciach(.new(rootPath: p.join(root.path, 'packages/ds/test'))).run(),
      ).throws<UnresolvedPackagesException>(
        .it()..has('packages', (e) => e.packages).deepEquals(['..']),
      );
    },
  );

  test('throws for a package in a dot directory', () {
    write(
      'packages/ds/.dart_tool/package_config.json',
      packageConfig({'ds': '.'}),
    );
    write('.github/tool/pubspec.yaml', 'name: tool\n');
    write('.github/tool/bin/tool.dart', 'void main() {}\n');

    check(
      Ciach(.new(rootPath: root.path)).run(),
    ).throws<UnresolvedPackagesException>(
      .it()..has('packages', (e) => e.packages).deepEquals(['.github/tool']),
    );
  });

  test('runs when include globs leave the unresolved packages out', () {
    write('.github/tool/pubspec.yaml', 'name: tool\n');
    write('.github/tool/bin/tool.dart', 'void main() {}\n');

    check(
      Ciach(.new(rootPath: root.path, includeGlobs: ['lib/**'])).run(),
    ).completes(.it()..has('filesScanned', (r) => r.filesScanned).equals(1));
  });

  test('runs when the unresolved package is excluded', () {
    check(
      Ciach(.new(rootPath: root.path, excludeGlobs: ['packages/ds/**'])).run(),
    ).completes(.it()..has('filesScanned', (r) => r.filesScanned).equals(1));
  });
}
