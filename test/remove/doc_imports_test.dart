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

/// `--remove` with an empty file that a `@docImport` names.
void main() {
  /// Deletes the empty `lib/dead.dart` of a package whose `lib/user.dart` has
  /// [user], and returns the new content of `lib/user.dart` and the result.
  ({String user, RemovalResult result}) deleteDead(
    String user, {
    String dead = '',
  }) {
    final package = writeTempPackage('pkg', {
      'lib/dead.dart': dead,
      'lib/user.dart': user,
    });
    final result = removeDeclarations(
      const [],
      package.path,
      emptyFiles: const ['lib/dead.dart'],
    );
    return (
      user: File(p.join(package.path, 'lib/user.dart')).readAsStringSync(),
      result: result,
    );
  }

  const code = '\nvoid kept() {}\n';

  group('the doc import of a deleted file is removed', () {
    for (final (name, before, after) in [
      (
        'with a `library;` that has no other comment',
        "// License.\n\n/// @docImport 'dead.dart';\nlibrary;\n",
        '// License.\n\n',
      ),
      (
        'but not a `library` with a name',
        "/// @docImport 'dead.dart';\nlibrary user;\n",
        'library user;\n',
      ),
      (
        'but not a `library` with an annotation',
        "/// @docImport 'dead.dart';\n@deprecated\nlibrary;\n",
        '@deprecated\nlibrary;\n',
      ),
      (
        'after other text, with the blank line before it',
        "/// Text.\n///\n/// @docImport 'dead.dart';\nlibrary;\n",
        '/// Text.\nlibrary;\n',
      ),
      (
        'before other text, with the blank line after it',
        "/// @docImport 'dead.dart';\n///\n/// Text.\nlibrary;\n",
        '/// Text.\nlibrary;\n',
      ),
      (
        'between two paragraphs, with one of the blank lines',
        "/// A.\n///\n/// @docImport 'dead.dart';\n///\n/// B.\nlibrary;\n",
        '/// A.\n///\n/// B.\nlibrary;\n',
      ),
      (
        'with Windows line ends',
        "/// Text.\r\n///\r\n/// @docImport 'dead.dart';\r\nlibrary;\r\n",
        '/// Text.\r\nlibrary;\r\n',
      ),
      (
        'each time that the file is named, but no other file',
        "/// @docImport 'dart:async';\n"
            "/// @docImport 'dead.dart' as d;\n"
            "/// @docImport 'package:pkg/dead.dart' show A hide B;\n"
            'library;\n',
        "/// @docImport 'dart:async';\nlibrary;\n",
      ),
      (
        'together with the import of the file',
        "/// @docImport 'dead.dart';\nlibrary;\n\nimport 'dead.dart';\n",
        '\n',
      ),
      (
        'in a part',
        "/// @docImport 'dead.dart';\npart of 'library.dart';\n",
        "part of 'library.dart';\n",
      ),
    ]) {
      test(name, () {
        final (:user, :result) = deleteDead('$before$code');
        expect(user, '$after$code');
        expect(result.deletedFiles.single.filePath, 'lib/dead.dart');
        expect(result.deletedFiles.single.unlinkedFrom, ['lib/user.dart']);
      });
    }
  });

  group('an empty file stays when the line of its doc import', () {
    for (final (name, comment) in const [
      ('is in a block comment', "/**\n * @docImport 'dead.dart';\n */"),
      ('has other text', "/// @docImport 'dead.dart'; Text."),
      ('does not end it', "/// @docImport 'dead.dart'\n///   show A;"),
      (
        'has a condition',
        "/// @docImport 'a.dart' if (dart.library.io) 'dead.dart';",
      ),
    ]) {
      test(name, () {
        final source = '$comment\nlibrary;\n$code';
        final (:user, :result) = deleteDead(source);
        expect(user, source);
        expect(result.deletedFiles, isEmpty);
      });
    }
  });

  test('a string that looks like a doc import is not one', () {
    const source = "const s = '''\n/// @docImport 'dead.dart';\n''';\n";
    final (:user, :result) = deleteDead(source);
    expect(user, source);
    expect(result.deletedFiles.single.unlinkedFrom, isEmpty);
  });

  test('an empty file can have a doc import of itself', () {
    final (user: _, :result) = deleteDead(
      code,
      dead: "/// @docImport 'dead.dart';\nlibrary;\n",
    );
    expect(result.deletedFiles.single.filePath, 'lib/dead.dart');
  });
}
