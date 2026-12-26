@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/finder.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/remove/remover.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/temp_package.dart';

/// Files with nothing but directives and comments before any removal: found
/// by the finder, deleted by `--remove`.
void main() {
  late Directory root;

  String read(String path) => File(p.join(root.path, path)).readAsStringSync();

  bool exists(String path) => File(p.join(root.path, path)).existsSync();

  Future<FinderResult> run({List<String> exportedPackages = const []}) => Ciach(
    .new(rootPath: root.path, exportedPackages: exportedPackages),
  ).run();

  setUp(() {
    root = writeTempPackage('pkg', const {
      'lib/blank.dart': '''
// Everything that was here moved to user.dart.
library;

import 'dart:async';
''',
      'lib/zero.dart': '',
      'lib/owner.dart': '''
part 'hollow_part.dart';

void owned() {}
''',
      'lib/hollow_part.dart': "part of 'owner.dart';\n",
      'lib/io.dart': 'void platform() {}\n',
      'lib/web.dart': '// Nothing to do on the web.\n',
      'lib/user.dart': '''
import 'blank.dart';
import 'io.dart' if (dart.library.js_interop) 'web.dart';

void use() => platform();
''',
      'lib/barrel.dart': "export 'user.dart';\n",
      'tool/scratch.dart': '/* TODO */\n',
    });
  });

  test('lists the files with nothing but directives and comments', () async {
    final result = await run();
    check(result)
      ..has('emptyFiles', (f) => f.emptyFiles).deepEquals([
        'lib/blank.dart',
        'lib/hollow_part.dart',
        'lib/zero.dart',
        'tool/scratch.dart',
      ])
      ..has(
        'emptyVariants',
        (f) => f.emptyVariants,
      ).deepEquals(['lib/web.dart']);
  });

  test(
    'a file other packages can import is left out when its package is exported',
    () async {
      final result = await run(exportedPackages: const ['**']);
      check(result)
        ..has(
          'emptyFiles',
          (f) => f.emptyFiles,
        ).deepEquals(['tool/scratch.dart'])
        ..has('emptyVariants', (f) => f.emptyVariants).isEmpty;
    },
  );

  test('removal deletes them and drops the directives naming them', () async {
    final result = await run();
    final removal = removeDeclarations(
      const [],
      root.path,
      emptyFiles: result.emptyFiles,
    );

    check(removal)
      ..has('filesChanged', (r) => r.filesChanged).equals(0)
      ..deletedFiles
          .has('filePaths', (files) => files.map((d) => d.filePath))
          .deepEquals(result.emptyFiles);
    check(result.emptyFiles.where(exists)).isEmpty;
    check(read('lib/owner.dart')).equals('\nvoid owned() {}\n');
    check(read('lib/user.dart')).equals('''
import 'io.dart' if (dart.library.js_interop) 'web.dart';

void use() => platform();
''');
    check(exists('lib/web.dart')).isTrue;
    check(await run())
      ..has('emptyFiles', (f) => f.emptyFiles).isEmpty
      ..has(
        'emptyVariants',
        (f) => f.emptyVariants,
      ).deepEquals(['lib/web.dart']);
  });
}
