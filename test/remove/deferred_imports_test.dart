/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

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

    expect(
      {
        for (final path in files.keys)
          path: File(p.join(package.path, path)).readAsStringSync(),
      },
      {...files, 'lib/dead.dart': ''},
    );
    expect(result.deletedFiles, isEmpty);
    expect(result.keptFiles, isEmpty);
    expect(result.deferredFiles.single.filePath, 'lib/dead.dart');
    expect(result.deferredFiles.single.namedIn, ['bin/main.dart']);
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

      expect(result.deletedFiles.single.filePath, 'lib/dead.dart');
      expect(result.deferredFiles.single.filePath, 'lib/barrel.dart');
      expect(
        File(p.join(package.path, 'bin/main.dart')).readAsStringSync(),
        main('barrel'),
      );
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
      expect(result.deletedFiles.map((file) => file.filePath), [
        'lib/b.dart',
        'lib/a.dart',
      ]);
      expect(result.deferredFiles, isEmpty);
    },
  );
}
