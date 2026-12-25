/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/project_config/project_files.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/temp_dir.dart';

void main() {
  late Directory root;

  setUp(() => root = createTempDir());

  void write(String path) => root.write(path, '');

  test('`scanPackageTree` does not follow a link to a directory', () {
    [
      'outside/pubspec.yaml',
      'outside/lib/linked.dart',
      'app/lib/app.dart',
    ].forEach(write);
    Link(
      p.join(root.path, 'app', 'shared'),
    ).createSync(p.join(root.path, 'outside'));

    final tree = scanPackageTree(p.join(root.path, 'app'));

    check(tree)
      ..has(
        'dartFiles',
        (r) => r.dartFiles,
      ).deepEquals({p.join(root.path, 'app', 'lib', 'app.dart')})
      ..has('libDirs', (r) => r.libDirs).isEmpty;
  });

  test('`escapeGlob` escapes each glob metacharacter with a backslash', () {
    check(
      escapeGlob(r'a*b?[c]{d,e}\f.dart'),
    ).equals(r'a\*b\?\[c\]\{d\,e\}\\f.dart');
  });

  test(
    'gives each Dart file to the innermost package, and lists the packages that have none',
    () {
      [
        'pubspec.yaml',
        'lib/app.dart',
        'packages/plugin/pubspec.yaml',
        'packages/plugin/lib/plugin.dart',
        'packages/plugin/example/pubspec.yaml',
        'packages/plugin/example/lib/main.dart',
        'packages/plugin-tools/bin/tool.dart',
        'packages/empty/pubspec.yaml',
      ].forEach(write);
      final tree = scanPackageTree(root.path);
      final dirs = packageDirs(root.path, tree);

      check(dirs).deepEquals([
        '',
        'packages/empty',
        'packages/plugin',
        'packages/plugin/example',
      ]);
      check({
        for (final MapEntry(key: dir, value: files) in dartFilesByPackage(
          root.path,
          dirs,
          tree,
        ).entries)
          dir: {for (final file in files) p.relative(file, from: root.path)},
      }).deepEquals({
        '': {'lib/app.dart', 'packages/plugin-tools/bin/tool.dart'},
        'packages/plugin': {'packages/plugin/lib/plugin.dart'},
        'packages/plugin/example': {'packages/plugin/example/lib/main.dart'},
      });
    },
  );
}
