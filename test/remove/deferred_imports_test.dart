/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/package_removal.dart';

/// `--remove` with an empty file that a deferred import names.
void main() {
  String main(String library) =>
      '''
import 'package:pkg/$library.dart' deferred as lazy;

Future<void> main() => lazy.loadLibrary();
''';

  test('an empty file that a deferred import names stays, and is listed', () {
    final (:changes, :result) = removeGone({
      'lib/dead.dart': 'void gone() {}\n',
      'lib/user.dart': '''
import 'dead.dart';

void kept() {}
''',
      'bin/main.dart': main('dead'),
    });

    check(changes).deepEquals({'lib/dead.dart': ''});
    check(result)
      ..keptFiles.isEmpty
      ..deferredFiles.single.which(
        .it()
          ..has('filePath', (file) => file.filePath).equals('lib/dead.dart')
          ..has(
            'namedIn',
            (file) => file.namedIn,
          ).deepEquals(['bin/main.dart']),
      );
  });

  test(
    'a library that a deferred import names stays when its only export is deleted',
    () {
      final (:changes, :result) = removeGone({
        'lib/dead.dart': 'void gone() {}\n',
        'lib/barrel.dart': "export 'dead.dart';\n",
        'bin/main.dart': main('barrel'),
      });

      check(changes).deepEquals({'lib/dead.dart': null, 'lib/barrel.dart': ''});
      check(result).deferredFiles.single
          .has('filePath', (file) => file.filePath)
          .equals('lib/barrel.dart');
    },
  );

  test(
    'an empty file is deleted after the only file with a deferred import of it',
    () {
      final (changes: _, :result) = removeGone(
        const {
          'lib/a.dart': '',
          'lib/b.dart': "import 'a.dart' deferred as a;\n",
        },
        emptyFiles: const ['lib/a.dart', 'lib/b.dart'],
      );
      check(result)
        ..deletedFiles
            .has('filePaths', (files) => files.map((file) => file.filePath))
            .deepEquals(['lib/b.dart', 'lib/a.dart'])
        ..deferredFiles.isEmpty;
    },
  );
}

extension on Subject<RemovalResult> {
  Subject<List<KeptFile>> get deferredFiles =>
      has('deferredFiles', (r) => r.deferredFiles);
}
