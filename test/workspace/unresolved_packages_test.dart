/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/package_config.dart';
import '../support/temp_dir.dart';

void main() {
  late Directory root;

  setUp(() => root = createTempDir());

  void write(String path, String contents) => root.write(path, contents);

  /// Returns the paths, relative to [root], of the unresolved packages that
  /// hold [files].
  List<String> unresolved(List<String> files) => [
    for (final package in unresolvedPackages(
      files.map((file) => p.join(root.path, file)),
    ))
      relativePosix(package, root.path),
  ];

  test('a package with its own package config is resolved', () {
    write('pubspec.yaml', 'name: app\n');
    write('.dart_tool/package_config.json', packageConfig({'app': '.'}));

    check(unresolved(['lib/a.dart', 'test/a_test.dart'])).isEmpty;
  });

  test('a package without its own package config is unresolved', () {
    write('pubspec.yaml', 'name: app\n');

    check(unresolved(['lib/a.dart', 'test/a_test.dart'])).deepEquals(['.']);
  });

  test('a nested package needs its own package config', () {
    write(
      'pubspec.yaml',
      'name: app\ndependencies: {ds: {path: packages/ds}}\n',
    );
    write(
      '.dart_tool/package_config.json',
      packageConfig({'app': '.', 'ds': 'packages/ds'}),
    );
    write('packages/ds/pubspec.yaml', 'name: ds\n');

    check(
      unresolved([
        'lib/a.dart',
        'packages/ds/lib/ds.dart',
        'packages/ds/test/helpers.dart',
      ]),
    ).deepEquals(['packages/ds']);
  });

  test('a workspace member listed in the workspace config is resolved', () {
    write('pubspec.yaml', 'name: root\nworkspace: [packages/ds]\n');
    write(
      '.dart_tool/package_config.json',
      packageConfig({'root': '.', 'ds': 'packages/ds'}),
    );
    write('packages/ds/pubspec.yaml', 'name: ds\nresolution: workspace\n');

    check(unresolved(['packages/ds/lib/ds.dart'])).isEmpty;
  });

  test('a workspace member is unresolved if the workspace has no config', () {
    write('pubspec.yaml', 'name: root\nworkspace: [packages/ds]\n');
    write('packages/ds/pubspec.yaml', 'name: ds\nresolution: workspace\n');

    check(unresolved(['packages/ds/lib/ds.dart'])).deepEquals(['packages/ds']);
  });

  test('a workspace member the workspace config omits is unresolved', () {
    write('pubspec.yaml', 'name: root\nworkspace: [packages/ds]\n');
    write('.dart_tool/package_config.json', packageConfig({'root': '.'}));
    write('packages/ds/pubspec.yaml', 'name: ds\nresolution: workspace\n');

    check(unresolved(['packages/ds/lib/ds.dart'])).deepEquals(['packages/ds']);
  });

  test('ignores a file outside any package', () {
    check(unresolved(['tool/script.dart'])).isEmpty;
  });
}
