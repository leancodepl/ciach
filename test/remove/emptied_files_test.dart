import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/finder_log.dart';
import '../support/package_config.dart';
import '../support/temp_dir.dart';

/// `--remove` deleting the files it leaves empty, and the directives naming
/// them.
void main() {
  late Directory tempDir;

  setUp(() => tempDir = createTempDir());

  group('emptied files', () {
    void write(String relativePath, String content) =>
        tempDir.write(relativePath, content);

    String read(String relativePath) => File(
      p.join(tempDir.path, p.joinAll(p.posix.split(relativePath))),
    ).readAsStringSync();

    bool exists(String relativePath) => File(
      p.join(tempDir.path, p.joinAll(p.posix.split(relativePath))),
    ).existsSync();

    /// `void gone() {}` on line index [line].
    UnusedDeclaration gone(String filePath, {int line = 2}) => .new(
      name: 'gone',
      kind: .function,
      filePath: filePath,
      line: line + 1,
      column: 6,
      isPrivate: false,
      range: (startLine: line, startColumn: 0, endLine: line, endColumn: 14),
    );

    setUp(() {
      write('pubspec.yaml', 'name: pkg\n');
      write('.dart_tool/package_config.json', packageConfig({'pkg': '.'}));
    });

    test('deletes a file left with nothing but imports and drops the '
        'directives naming it — relative, package:, and an export', () {
      write('lib/dead.dart', '''
import 'dart:async';

void gone() {}
''');
      write('lib/user.dart', '''
import 'package:pkg/dead.dart';
import 'dart:io';

void kept() {}
''');
      write('lib/sub/relative.dart', '''
import '../dead.dart' show gone;

void alsoKept() {}
''');
      write('lib/barrel.dart', '''
export 'dead.dart';
export 'user.dart';
''');

      final result = removeDeclarations([gone('lib/dead.dart')], tempDir.path);

      check(exists('lib/dead.dart')).isFalse;
      check(result.filesChanged).equals(1);
      final deleted = result.deletedFiles.single;
      check(deleted)
        ..has('filePath', (r) => r.filePath).equals('lib/dead.dart')
        ..has('unlinkedFrom', (r) => r.unlinkedFrom).deepEquals([
          'lib/barrel.dart',
          'lib/sub/relative.dart',
          'lib/user.dart',
        ]);
      check(read('lib/user.dart')).equals('''
import 'dart:io';

void kept() {}
''');
      check(read('lib/sub/relative.dart')).equals('\nvoid alsoKept() {}\n');
      check(read('lib/barrel.dart')).equals("export 'user.dart';\n");
    });

    test(
      'drops an import below other directives, and a second one after the file it names is emptied by the first drop',
      () {
        write('lib/dead.dart', '''
import 'dart:async';

void gone() {}
''');
        write('lib/mid.dart', '''
import 'dead.dart';
''');
        write('lib/user.dart', '''
import 'dart:io';
import 'dead.dart';
import 'mid.dart';

void kept() {}
''');

        final result = removeDeclarations([
          gone('lib/dead.dart'),
        ], tempDir.path);

        check(
          result.deletedFiles.map((d) => d.filePath),
        ).deepEquals(['lib/dead.dart', 'lib/mid.dart']);
        check(read('lib/user.dart')).equals('''
import 'dart:io';

void kept() {}
''');
      },
    );

    test('a dropped import takes the comment at the end of its line', () {
      write('lib/dead.dart', 'void gone() {}\n');
      write('lib/user.dart', '''
import 'dead.dart'; // ignore: unused_import
import 'dart:io';

void kept() {}
''');

      removeDeclarations([gone('lib/dead.dart', line: 0)], tempDir.path);

      check(read('lib/user.dart')).equals('''
import 'dart:io';

void kept() {}
''');
    });

    test('a `library` line and comments do not keep a file', () {
      write('lib/dead.dart', '''
// Copyright: nobody.

/// Docs for the library.
library dead;

// ignore_for_file: unused_import
import 'dart:async';

/// Gone.
void gone() {}
''');
      removeDeclarations([gone('lib/dead.dart', line: 9)], tempDir.path);
      check(exists('lib/dead.dart')).isFalse;
    });

    test(
      'a file that exports something stays, even once its own last declaration is gone',
      () {
        write('lib/dead.dart', '''
export 'other.dart';

void gone() {}
''');
        write('lib/other.dart', 'void other() {}\n');
        final result = removeDeclarations([
          gone('lib/dead.dart'),
        ], tempDir.path);
        check(exists('lib/dead.dart')).isTrue;
        check(read('lib/dead.dart')).equals("export 'other.dart';\n\n");
        check(result.deletedFiles).isEmpty;
      },
    );

    test('an export keeps its file whichever directives sit around it', () {
      // Only the export matters, not the import or the `show`.
      write('pubspec.yaml', 'name: pkg\n');
      write('lib/other.dart', 'class Kept {}\n');
      write('lib/dead.dart', '''
import 'dart:async';
export 'package:pkg/other.dart' show Kept;

class DeadClass {}
''');
      final result = removeDeclarations([
        const .new(
          name: 'DeadClass',
          kind: .class$,
          filePath: 'lib/dead.dart',
          line: 4,
          column: 7,
          isPrivate: false,
          range: (startLine: 3, startColumn: 0, endLine: 3, endColumn: 17),
        ),
      ], tempDir.path);

      check(exists('lib/dead.dart')).isTrue;
      check(result.deletedFiles).isEmpty;
      check(read('lib/dead.dart'))
        ..contains("export 'package:pkg/other.dart'")
        ..doesNotContain('DeadClass');
    });

    test('a file that still owns a part stays', () {
      write('lib/dead.dart', '''
part 'dead.g.dart';

void gone() {}
''');
      write('lib/dead.g.dart', "part of 'dead.dart';\n");
      removeDeclarations([gone('lib/dead.dart')], tempDir.path);
      check(exists('lib/dead.dart')).isTrue;
      check(exists('lib/dead.g.dart')).isTrue;
    });

    test('an emptied part file is deleted with its `part` line, and the '
        'owner left with nothing but imports follows it', () {
      write('lib/owner.dart', '''
import 'dart:async';

part 'piece.dart';
''');
      write('lib/piece.dart', '''
part of 'owner.dart';

void gone() {}
''');
      write('bin/main.dart', '''
import 'package:pkg/owner.dart';

void main() {}
''');

      final result = removeDeclarations([gone('lib/piece.dart')], tempDir.path);

      check(exists('lib/piece.dart')).isFalse;
      check(exists('lib/owner.dart')).isFalse;
      check(
        result.deletedFiles.map((d) => d.filePath),
      ).deepEquals(['lib/piece.dart', 'lib/owner.dart']);
      check(read('bin/main.dart')).equals('\nvoid main() {}\n');
    });

    test(
      'a barrel left with nothing once its only export is deleted follows it',
      () {
        write('lib/dead.dart', '''
import 'dart:async';

void gone() {}
''');
        write('lib/barrel.dart', "export 'dead.dart';\n");
        write('bin/main.dart', '''
import 'package:pkg/barrel.dart';

void main() {}
''');

        final result = removeDeclarations([
          gone('lib/dead.dart'),
        ], tempDir.path);

        check(exists('lib/dead.dart')).isFalse;
        check(exists('lib/barrel.dart')).isFalse;
        check(
          result.deletedFiles.map((d) => d.filePath),
        ).deepEquals(['lib/dead.dart', 'lib/barrel.dart']);
        check(read('bin/main.dart')).equals('\nvoid main() {}\n');
      },
    );

    test('a file named in a conditional import stays', () {
      write('lib/dead.dart', '''
import 'dart:async';

void gone() {}
''');
      write('lib/switch.dart', '''
import 'stub.dart' if (dart.library.io) 'dead.dart';

void kept() {}
''');
      write('lib/stub.dart', 'void stub() {}\n');
      final result = removeDeclarations([gone('lib/dead.dart')], tempDir.path);
      check(exists('lib/dead.dart')).isTrue;
      check(result.deletedFiles).isEmpty;
      check(read('lib/switch.dart')).contains("'dead.dart'");
    });

    test(
      'emptied files that name each other in a chain of conditional imports are all deleted, in whichever order their names sort',
      () {
        write('lib/stub.dart', 'void stub() {}\n');

        /// Empties a file for each letter of [chain], where each file names the
        /// one before it in a conditional import, and returns the paths of the
        /// files deleted.
        Set<String> deletedFrom(String chain) {
          final declarations = <UnusedDeclaration>[];
          String? previous;
          for (final name in chain.split('')) {
            write('lib/$name.dart', '''
${previous?.let((name) => "import 'stub.dart' if (dart.library.io) '$name.dart';") ?? ''}

void gone() {}
''');
            declarations.add(gone('lib/$name.dart'));
            previous = name;
          }
          return {
            for (final file in removeDeclarations(
              declarations,
              tempDir.path,
            ).deletedFiles)
              file.filePath,
          };
        }

        const two = {'lib/a.dart', 'lib/b.dart'};
        const five = {...two, 'lib/c.dart', 'lib/d.dart', 'lib/e.dart'};
        const expected = {'ab': two, 'ba': two, 'abcde': five, 'edcba': five};
        check({
          for (final chain in expected.keys) chain: deletedFrom(chain),
        }).deepEquals(expected);
      },
    );

    test(
      'the log names each deleted file, and the files whose directives named it',
      () {
        write('lib/dead.dart', 'void gone() {}\n');
        write('lib/unnamed.dart', 'void gone() {}\n');
        write('lib/user.dart', '''
import 'dead.dart';

void kept() {}
''');
        write('lib/barrel.dart', '''
export 'dead.dart';
export 'user.dart';
''');
        final messages = logMessages('ciach.remover', .FINE);

        removeDeclarations([
          gone('lib/dead.dart', line: 0),
          gone('lib/unnamed.dart', line: 0),
        ], tempDir.path);

        check(
          messages.where((message) => message.startsWith('Deleted')),
        ).deepEquals([
          'Deleted lib/dead.dart: nothing left but library/import/part-of directives. Dropped the directives naming it from lib/barrel.dart, lib/user.dart.',
          'Deleted lib/unnamed.dart: nothing left but library/import/part-of directives.',
        ]);
      },
    );

    test(
      'both directives of a file that imports and exports a deleted file are dropped',
      () {
        write('lib/dead.dart', 'void gone() {}\n');
        write('lib/user.dart', '''
import 'dead.dart';
import 'dart:io';
export 'dead.dart';

void kept() {}
''');

        removeDeclarations([gone('lib/dead.dart', line: 0)], tempDir.path);

        check(read('lib/user.dart')).equals('''
import 'dart:io';

void kept() {}
''');
      },
    );

    test(
      'a `package:` URI of a package no package config lists keeps the file when the paths line up',
      () {
        write('lib/dead.dart', '''
import 'dart:async';

void gone() {}
''');
        write('lib/user.dart', '''
import 'package:mystery/dead.dart';

void kept() {}
''');
        removeDeclarations([gone('lib/dead.dart')], tempDir.path);
        check(exists('lib/dead.dart')).isTrue;
        check(read('lib/user.dart')).contains('package:mystery/dead.dart');
      },
    );

    test(
      'a `package:` URI of another package under the root is not this file',
      () {
        write('lib/dead.dart', '''
import 'dart:async';

void gone() {}
''');
        write('example/pubspec.yaml', 'name: sample\n');
        write(
          'example/.dart_tool/package_config.json',
          packageConfig({'sample': '.'}),
        );
        write('example/lib/dead.dart', 'void sampleDead() {}\n');
        write('example/bin/main.dart', '''
import 'package:sample/dead.dart';

void main() {}
''');
        removeDeclarations([gone('lib/dead.dart')], tempDir.path);
        check(exists('lib/dead.dart')).isFalse;
        check(
          read('example/bin/main.dart'),
        ).contains('package:sample/dead.dart');
      },
    );

    test(
      'a `package:` URI of a path dependency outside the root is not this file',
      () {
        write('app/pubspec.yaml', 'name: app\n');
        write(
          'app/.dart_tool/package_config.json',
          packageConfig({'app': '.', 'core': '../core'}),
        );
        write('app/lib/dead.dart', '''
import 'dart:async';

void gone() {}
''');
        write('app/lib/user.dart', '''
import 'package:core/dead.dart';

void kept() {}
''');
        write('core/pubspec.yaml', 'name: core\n');
        write('core/lib/dead.dart', 'void coreDead() {}\n');
        removeDeclarations([
          gone('lib/dead.dart'),
        ], p.join(tempDir.path, 'app'));
        check(exists('app/lib/dead.dart')).isFalse;
        check(read('app/lib/user.dart')).contains('package:core/dead.dart');
      },
    );

    test('a file nothing was removed from is never deleted, even if empty', () {
      write('lib/placeholder.dart', '// Reserved for later.\n');
      write('lib/dead.dart', '''
import 'placeholder.dart';

void gone() {}
''');
      removeDeclarations([gone('lib/dead.dart')], tempDir.path);
      check(exists('lib/dead.dart')).isFalse;
      check(exists('lib/placeholder.dart')).isTrue;
    });

    test('a file with a declaration left is not deleted, and its import of '
        'a deleted file is dropped whole even across lines', () {
      write('lib/dead.dart', 'void gone() {}\n');
      write('lib/user.dart', '''
import 'dead.dart'
    show gone,
        other;

/// Still here.
void kept() {}
''');
      removeDeclarations([gone('lib/dead.dart', line: 0)], tempDir.path);
      check(exists('lib/dead.dart')).isFalse;
      check(read('lib/user.dart')).equals('''

/// Still here.
void kept() {}
''');
    });

    test('a report-only finding does not empty its file', () {
      write('lib/dead.dart', 'void gone() {}\n');
      const blocked = UnusedDeclaration(
        name: 'gone',
        kind: .function,
        filePath: 'lib/dead.dart',
        line: 1,
        column: 6,
        isPrivate: false,
        range: (startLine: 0, startColumn: 0, endLine: 0, endColumn: 14),
        removalBlocked: true,
      );
      final result = removeDeclarations([blocked], tempDir.path);
      check(exists('lib/dead.dart')).isTrue;
      check(result)
        ..has('filesChanged', (r) => r.filesChanged).equals(0)
        ..deletedFiles.isEmpty;
    });

    test(
      'an emptied file that cannot be deleted stops the removal, which names that file',
      () {
        write('lib/dead.dart', 'void gone() {}\n');
        final lib = p.join(tempDir.path, 'lib');
        // A directory without write permission: its files can't be deleted.
        Process.runSync('chmod', ['555', lib]);
        addTearDown(() => Process.runSync('chmod', ['755', lib]));

        check(
            () => removeDeclarations([
              gone('lib/dead.dart', line: 0),
            ], tempDir.path),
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
  });
}
