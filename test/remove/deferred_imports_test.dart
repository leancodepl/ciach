/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/temp_package.dart';

/// `--remove` with an empty file that a deferred import names.
void main() {
  /// Removes the `void gone() {}` on line 1 of each file in [gone] from a
  /// package with [files], and returns the package and the result.
  ({Directory package, RemovalResult result}) removeGone(
    List<String> gone,
    Map<String, String> files,
  ) {
    final package = writeTempPackage('pkg', files);
    final result = removeDeclarations([
      for (final path in gone)
        .new(
          name: 'gone',
          kind: .function,
          filePath: path,
          line: 1,
          column: 6,
          isPrivate: false,
          range: (startLine: 0, startColumn: 0, endLine: 0, endColumn: 14),
        ),
    ], package.path);
    return (package: package, result: result);
  }

  String main(String library) =>
      '''
import 'package:pkg/$library.dart' deferred as lazy;

Future<void> main() => lazy.loadLibrary();
''';

  test('an empty file that a deferred import names stays, and is listed', () {
    final files = {
      'lib/dead.dart': 'void gone() {}\n',
      'lib/user.dart': '''
import 'dead.dart';

void kept() {}
''',
      'bin/main.dart': main('dead'),
    };
    final (:package, :result) = removeGone(const ['lib/dead.dart'], files);

    check({
      for (final path in files.keys)
        path: File(p.join(package.path, path)).readAsStringSync(),
    }).deepEquals({...files, 'lib/dead.dart': ''});
    check(result)
      ..deletedFiles.isEmpty
      ..keptFiles.isEmpty
      ..has(
        'deferredFiles.single.filePath',
        (r) => r.deferredFiles.single.filePath,
      ).equals('lib/dead.dart')
      ..has(
        'deferredFiles.single.namedIn',
        (r) => r.deferredFiles.single.namedIn,
      ).deepEquals(['bin/main.dart']);
  });

  test(
    'a library that a deferred import names stays when its only export is deleted',
    () {
      final (:package, :result) = removeGone(
        const ['lib/dead.dart'],
        {
          'lib/dead.dart': 'void gone() {}\n',
          'lib/barrel.dart': "export 'dead.dart';\n",
          'bin/main.dart': main('barrel'),
        },
      );

      check(result)
        ..deletedFiles.single
            .has('filePath', (it) => it.filePath)
            .equals('lib/dead.dart')
        ..has(
          'deferredFiles.single.filePath',
          (r) => r.deferredFiles.single.filePath,
        ).equals('lib/barrel.dart');
      check(
        File(p.join(package.path, 'bin/main.dart')).readAsStringSync(),
      ).equals(main('barrel'));
    },
  );

  test(
    'an empty file is deleted after the only file with a deferred import of it',
    () {
      final package = writeTempPackage('pkg', const {
        'lib/a.dart': '',
        'lib/b.dart': "import 'a.dart' deferred as a;\n",
      });
      final result = removeDeclarations(
        const [],
        package.path,
        emptyFiles: const ['lib/a.dart', 'lib/b.dart'],
      );
      check(result)
        ..deletedFiles
            .has('filePaths', (files) => files.map((file) => file.filePath))
            .deepEquals(['lib/b.dart', 'lib/a.dart'])
        ..has('deferredFiles', (r) => r.deferredFiles).isEmpty;
    },
  );
}
