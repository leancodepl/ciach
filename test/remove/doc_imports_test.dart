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

  const code = '''

void kept() {}
''';

  group('the doc import of a deleted file is removed', () {
    for (final (name, before, after) in const [
      (
        'with a `library;` that has no other comment',
        '''
// License.

/// @docImport 'dead.dart';
library;
''',
        '''
// License.

''',
      ),
      (
        'but not a `library` with a name',
        '''
/// @docImport 'dead.dart';
library user;
''',
        'library user;\n',
      ),
      (
        'but not a `library` with an annotation',
        '''
/// @docImport 'dead.dart';
@deprecated
library;
''',
        '''
@deprecated
library;
''',
      ),
      (
        'but not a `library;` before its comment',
        '''
library;

/// @docImport 'dead.dart';
import 'dart:io';
''',
        '''
library;

import 'dart:io';
''',
      ),
      (
        'after other text, with the blank line before it',
        '''
/// Text.
///
/// @docImport 'dead.dart';
library;
''',
        '''
/// Text.
library;
''',
      ),
      (
        'before other text, with the blank line after it',
        '''
/// @docImport 'dead.dart';
///
/// Text.
library;
''',
        '''
/// Text.
library;
''',
      ),
      (
        'between two paragraphs, with one of the blank lines',
        '''
/// A.
///
/// @docImport 'dead.dart';
///
/// B.
library;
''',
        '''
/// A.
///
/// B.
library;
''',
      ),
      (
        'each time that the file is named, but no other file',
        '''
/// @docImport 'dart:async';
/// @docImport 'dead.dart' as d;
/// @docImport 'package:pkg/dead.dart' show A hide B;
library;
''',
        '''
/// @docImport 'dart:async';
library;
''',
      ),
      (
        'together with the import of the file',
        '''
/// @docImport 'dead.dart';
library;

import 'dead.dart';
''',
        '\n',
      ),
      (
        'in a part',
        '''
/// @docImport 'dead.dart';
part of 'library.dart';
''',
        "part of 'library.dart';\n",
      ),
    ]) {
      test(name, () {
        final (:user, :result) = deleteDead('$before$code');
        check(user).equals('$after$code');
        check(result.deletedFiles.single)
          ..has('filePath', (r) => r.filePath).equals('lib/dead.dart')
          ..has(
            'unlinkedFrom',
            (r) => r.unlinkedFrom,
          ).deepEquals(['lib/user.dart']);
      });
    }

    test('with Windows line ends', () {
      const before = '''
/// Text.
///
/// @docImport 'dead.dart';
library;
''';
      const after = '''
/// Text.
library;
''';
      final (:user, result: _) = deleteDead(before.replaceAll('\n', '\r\n'));
      check(user).equals(after.replaceAll('\n', '\r\n'));
    });
  });

  group('an empty file stays when the line of its doc import', () {
    for (final (name, comment) in const [
      (
        'is in a block comment',
        '''
/**
 * @docImport 'dead.dart';
 */
''',
      ),
      ('has other text', "/// @docImport 'dead.dart'; Text.\n"),
      (
        'does not end it',
        '''
/// @docImport 'dead.dart'
///   show A;
''',
      ),
      (
        'has a comment in place of the `;`',
        "/// @docImport 'dead.dart' // Text.\n",
      ),
      (
        'has a condition',
        "/// @docImport 'a.dart' if (dart.library.io) 'dead.dart';\n",
      ),
    ]) {
      test(name, () {
        final source = '${comment}library;\n$code';
        final (:user, :result) = deleteDead(source);
        check(user).equals(source);
        check(result.deletedFiles).isEmpty;
      });
    }
  });

  test('a string that looks like a doc import is not one', () {
    const source = '''
const s = """
/// @docImport 'dead.dart';
""";
''';
    final (:user, :result) = deleteDead(source);
    check(user).equals(source);
    check(result.deletedFiles.single.unlinkedFrom).isEmpty;
  });

  test('an empty file can have a doc import of itself', () {
    final (user: _, :result) = deleteDead(
      code,
      dead: '''
/// @docImport 'dead.dart';
library;
''',
    );
    check(result.deletedFiles.single.filePath).equals('lib/dead.dart');
  });
}
