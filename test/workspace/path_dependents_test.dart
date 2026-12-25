import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/workspace/path_dependents.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/temp_dir.dart';

void main() {
  late String repository;
  late String core;

  void write(String path, String contents) =>
      Directory(repository).write(path, contents);

  setUp(() {
    repository = p.normalize(createTempDir().path);
    core = p.join(repository, 'pkgs', 'core');
    Directory(p.join(repository, '.git')).createSync();
    write('pkgs/core/pubspec.yaml', 'name: core');
    write('pkgs/app/pubspec.yaml', '''
name: app
dependencies:
  core: {path: ../core}
''');
    write('pkgs/other/pubspec.yaml', '''
name: other
dependencies:
  unrelated: {path: ../unrelated}
''');
  });

  test('names the packages outside the analysis root', () {
    check(
      pathDependentsOutside(core, core),
    ).deepEquals([p.join(repository, 'pkgs', 'app')]);
  });

  test('names a dependent above the scanned package', () {
    write('pubspec.yaml', '''
name: root_app
dependencies:
  core: {path: pkgs/core}
''');
    final dependents = pathDependentsOutside(core, core);
    check(
      dependents,
    ).deepEquals([repository, p.join(repository, 'pkgs', 'app')]);
    // The analysis root to suggest is the repository, not its parent.
    check(commonAncestor([core, ...dependents])).equals(repository);
  });

  test('is empty for a package at the repository root', () {
    write('pubspec.yaml', 'name: root_app');
    check(pathDependentsOutside(repository, repository)).isEmpty;
  });

  test('is empty when the analysis root covers them', () {
    check(pathDependentsOutside(core, p.join(repository, 'pkgs'))).isEmpty;
  });

  test(
    'names the dependents of a pub workspace member that are outside the workspace',
    () {
      write('ws/core/pubspec.yaml', 'name: core\nresolution: workspace\n');
      write('ws/app/pubspec.yaml', '''
name: app
dependencies:
  core: {path: ../core}
''');
      write('outside/pubspec.yaml', '''
name: outside
dependencies:
  core: {path: ../ws/core}
''');
      final workspace = p.join(repository, 'ws');

      check(
        pathDependentsOutside(p.join(workspace, 'core'), workspace),
      ).deepEquals([p.join(repository, 'outside')]);
    },
  );

  test('is empty outside a git repository', () {
    Directory(p.join(repository, '.git')).deleteSync();
    check(pathDependentsOutside(core, core)).isEmpty;
  });
}
