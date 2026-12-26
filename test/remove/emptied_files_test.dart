import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/finder_log.dart';
import '../support/findings_in_source.dart';
import '../support/package_config.dart';
import '../support/package_removal.dart';
import '../support/temp_package.dart';

/// `--remove` deleting the files it leaves empty, and the directives naming
/// them.
void main() {
  const gone = 'void gone() {}';

  /// A file that is left with nothing but an import once [gone] goes.
  const importAndGone =
      '''
import 'dart:async';

$gone
''';

  Iterable<String> deletedPaths(RemovalResult result) =>
      result.deletedFiles.map((file) => file.filePath);

  test('deletes a file left with nothing but imports and drops the '
      'directives naming it — relative, package:, and an export', () {
    final (:changes, :result) = removeGone(const {
      'lib/dead.dart': importAndGone,
      'lib/user.dart': '''
import 'package:pkg/dead.dart';
import 'dart:io';

void kept() {}
''',
      'lib/sub/relative.dart': '''
import '../dead.dart' show gone;

void alsoKept() {}
''',
      'lib/barrel.dart': '''
export 'dead.dart';
export 'user.dart';
''',
    });

    check(changes).deepEquals({
      'lib/dead.dart': null,
      'lib/user.dart': '''
import 'dart:io';

void kept() {}
''',
      'lib/sub/relative.dart': '\nvoid alsoKept() {}\n',
      'lib/barrel.dart': "export 'user.dart';\n",
    });
    check(result)
      ..has('filesChanged', (r) => r.filesChanged).equals(1)
      ..deletedFiles.single
          .has('unlinkedFrom', (file) => file.unlinkedFrom)
          .deepEquals([
            'lib/barrel.dart',
            'lib/sub/relative.dart',
            'lib/user.dart',
          ]);
  });

  test(
    'drops an import below other directives, and a second one after the file it names is emptied by the first drop',
    () {
      final (:changes, :result) = removeGone(const {
        'lib/dead.dart': importAndGone,
        'lib/mid.dart': "import 'dead.dart';\n",
        'lib/user.dart': '''
import 'dart:io';
import 'dead.dart';
import 'mid.dart';

void kept() {}
''',
      });

      check(changes).deepEquals({
        'lib/dead.dart': null,
        'lib/mid.dart': null,
        'lib/user.dart': '''
import 'dart:io';

void kept() {}
''',
      });
      check(deletedPaths(result)).deepEquals(['lib/dead.dart', 'lib/mid.dart']);
    },
  );

  test('every directive that names a deleted file is dropped whole', () {
    // By the directives of `user.dart`, those that stay.
    const expected = {
      // With the comment at the end of its line.
      '''
import 'dead.dart'; // ignore: unused_import
import 'dart:io';
''':
          "import 'dart:io';\n",
      // An import and an export of the same file.
      '''
import 'dead.dart';
import 'dart:io';
export 'dead.dart';
''':
          "import 'dart:io';\n",
      // Across lines.
      '''
import 'dead.dart'
    show gone,
        other;
''':
          '',
    };
    const code = '''

/// Still here.
void kept() {}
''';
    check({
      for (final directives in expected.keys)
        directives: removeGone({
          'lib/dead.dart': '$gone\n',
          'lib/user.dart': '$directives$code',
        }).changes,
    }).deepEquals({
      for (final MapEntry(key: directives, value: left) in expected.entries)
        directives: {'lib/dead.dart': null, 'lib/user.dart': '$left$code'},
    });
  });

  test('a `library` line and comments do not keep a file', () {
    check(
      removeGone(const {
        'lib/dead.dart':
            '''
// Copyright: nobody.

/// Docs for the library.
library dead;

// ignore_for_file: unused_import
import 'dart:async';

/// Gone.
$gone
''',
      }).changes,
    ).deepEquals({'lib/dead.dart': null});
  });

  test(
    'a file that has an `export` or a `part` stays once its last declaration is gone',
    () {
      const directives = [
        "export 'other.dart';\n",
        '''
import 'dart:async';
export 'package:pkg/other.dart' show Kept;
''',
        "part 'dead.g.dart';\n",
      ];
      check({
        for (final directive in directives)
          directive: removeGone({
            'lib/dead.dart': '$directive\n$gone\n',
            'lib/other.dart': 'class Kept {}\n',
            'lib/dead.g.dart': "part of 'dead.dart';\n",
          }).changes,
      }).deepEquals({
        for (final directive in directives)
          directive: {'lib/dead.dart': '$directive\n'},
      });
    },
  );

  test('an emptied part file is deleted with its `part` line, and the '
      'owner left with nothing but imports follows it', () {
    final (:changes, :result) = removeGone(const {
      'lib/owner.dart': '''
import 'dart:async';

part 'piece.dart';
''',
      'lib/piece.dart':
          '''
part of 'owner.dart';

$gone
''',
      'bin/main.dart': '''
import 'package:pkg/owner.dart';

void main() {}
''',
    });

    check(changes).deepEquals({
      'lib/owner.dart': null,
      'lib/piece.dart': null,
      'bin/main.dart': '\nvoid main() {}\n',
    });
    check(
      deletedPaths(result),
    ).deepEquals(['lib/piece.dart', 'lib/owner.dart']);
  });

  test(
    'a barrel left with nothing once its only export is deleted follows it',
    () {
      final (:changes, :result) = removeGone(const {
        'lib/dead.dart': importAndGone,
        'lib/barrel.dart': "export 'dead.dart';\n",
        'bin/main.dart': '''
import 'package:pkg/barrel.dart';

void main() {}
''',
      });

      check(changes).deepEquals({
        'lib/dead.dart': null,
        'lib/barrel.dart': null,
        'bin/main.dart': '\nvoid main() {}\n',
      });
      check(
        deletedPaths(result),
      ).deepEquals(['lib/dead.dart', 'lib/barrel.dart']);
    },
  );

  test('a file named in a conditional import stays', () {
    check(
      removeGone(const {
        'lib/dead.dart': importAndGone,
        'lib/switch.dart': '''
import 'stub.dart' if (dart.library.io) 'dead.dart';

void kept() {}
''',
        'lib/stub.dart': 'void stub() {}\n',
      }).changes,
    ).deepEquals({'lib/dead.dart': "import 'dart:async';\n\n"});
  });

  test(
    'emptied files that name each other in a chain of conditional imports are all deleted, in whichever order their names sort',
    () {
      /// Empties a file for each of [names], where each file names the one
      /// before it in a conditional import, and returns the names of the files
      /// deleted.
      Set<String> deletedFrom(List<String> names) => deletedPaths(
        removeGone({
          'lib/stub.dart': 'void stub() {}\n',
          for (final (i, name) in names.indexed)
            'lib/$name.dart':
                '''
${i == 0 ? '' : "import 'stub.dart' if (dart.library.io) '${names[i - 1]}.dart';"}

$gone
''',
        }).result,
      ).map(p.basenameWithoutExtension).toSet();

      const chains = ['ab', 'ba', 'abcde', 'edcba'];
      check({
        for (final chain in chains) chain: deletedFrom(chain.split('')),
      }).deepEquals({
        for (final chain in chains) chain: chain.split('').toSet(),
      });
    },
  );

  test(
    'the log names each deleted file, and the files whose directives named it',
    () {
      final messages = logMessages('ciach.remover', .FINE);

      removeGone(const {
        'lib/dead.dart': '$gone\n',
        'lib/unnamed.dart': '$gone\n',
        'lib/user.dart': '''
import 'dead.dart';

void kept() {}
''',
        'lib/barrel.dart': '''
export 'dead.dart';
export 'user.dart';
''',
      });

      check(
        messages.where((message) => message.startsWith('Deleted')),
      ).deepEquals([
        'Deleted lib/dead.dart: nothing left but library/import/part-of directives. Dropped the directives naming it from lib/barrel.dart, lib/user.dart.',
        'Deleted lib/unnamed.dart: nothing left but library/import/part-of directives.',
      ]);
    },
  );

  test(
    'a `package:` URI of a package no package config lists keeps the file when the paths line up',
    () {
      check(
        removeGone(const {
          'lib/dead.dart': importAndGone,
          'lib/user.dart': '''
import 'package:mystery/dead.dart';

void kept() {}
''',
        }).changes,
      ).deepEquals({'lib/dead.dart': "import 'dart:async';\n\n"});
    },
  );

  test(
    'a `package:` URI of another package under the root is not this file',
    () {
      check(
        removeGone({
          'lib/dead.dart': importAndGone,
          'example/pubspec.yaml': 'name: sample\n',
          'example/.dart_tool/package_config.json': packageConfig({
            'sample': '.',
          }),
          'example/lib/dead.dart': 'void sampleDead() {}\n',
          'example/bin/main.dart': '''
import 'package:sample/dead.dart';

void main() {}
''',
        }).changes,
      ).deepEquals({'lib/dead.dart': null});
    },
  );

  test(
    'a `package:` URI of a path dependency outside the root is not this file',
    () {
      const user = '''
import 'package:core/dead.dart';

void kept() {}
''';
      final app = p.join(
        writeTempPackage('workspace', {
          'app/pubspec.yaml': 'name: app\n',
          'app/.dart_tool/package_config.json': packageConfig({
            'app': '.',
            'core': '../core',
          }),
          'app/lib/dead.dart': importAndGone,
          'app/lib/user.dart': user,
          'core/pubspec.yaml': 'name: core\n',
          'core/lib/dead.dart': 'void coreDead() {}\n',
        }).path,
        'app',
      );

      removeDeclarations([
        findingOf(importAndGone, gone, filePath: 'lib/dead.dart'),
      ], app);

      check(File(p.join(app, 'lib/dead.dart')).existsSync()).isFalse;
      check(File(p.join(app, 'lib/user.dart')).readAsStringSync()).equals(user);
    },
  );

  test('a file nothing was removed from is never deleted, even if empty', () {
    check(
      removeGone(const {
        'lib/placeholder.dart': '// Reserved for later.\n',
        'lib/dead.dart':
            '''
import 'placeholder.dart';

$gone
''',
      }).changes,
    ).deepEquals({'lib/dead.dart': null});
  });

  test('a report-only finding does not empty its file', () {
    final root = writeTempPackage('pkg', const {'lib/dead.dart': gone}).path;

    check(
        removeDeclarations([
          findingOf(
            gone,
            gone,
            filePath: 'lib/dead.dart',
            removalBlocked: true,
          ),
        ], root),
      )
      ..has('filesChanged', (r) => r.filesChanged).equals(0)
      ..deletedFiles.isEmpty;
    check(File(p.join(root, 'lib/dead.dart')).existsSync()).isTrue;
  });

  test(
    'an emptied file that cannot be deleted stops the removal, which names that file',
    () {
      final root = writeTempPackage('pkg', const {'lib/dead.dart': gone}).path;
      final lib = p.join(root, 'lib');
      // A directory without write permission: its files can't be deleted.
      Process.runSync('chmod', ['555', lib]);
      addTearDown(() => Process.runSync('chmod', ['755', lib]));

      check(
          () => removeDeclarations([
            findingOf(gone, gone, filePath: 'lib/dead.dart'),
          ], root),
        ).throws<RemovalException>()
        ..has('filePath', (e) => e.filePath).equals('lib/dead.dart')
        ..has('cause', (e) => e.cause).equals('Permission denied')
        ..has(
          'changedFiles',
          (e) => e.changedFiles,
        ).deepEquals(['lib/dead.dart']);
    },
    testOn: '!windows',
  );
}
