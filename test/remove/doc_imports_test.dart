/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../support/package_removal.dart';

/// `--remove` with an empty file that a `@docImport` names.
void main() {
  /// Deletes the empty `lib/dead.dart`, which holds [dead], of a package
  /// whose `lib/user.dart` has [user].
  PackageRemoval deleteDead(String user, {String dead = ''}) => removeGone(
    {'lib/dead.dart': dead, 'lib/user.dart': user},
    emptyFiles: const ['lib/dead.dart'],
  );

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
        final (:changes, :result) = deleteDead('$before$code');
        check(
          changes,
        ).deepEquals({'lib/dead.dart': null, 'lib/user.dart': '$after$code'});
        check(
          result.deletedFiles.single.unlinkedFrom,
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
      check(deleteDead(before.replaceAll('\n', '\r\n')).changes).deepEquals({
        'lib/dead.dart': null,
        'lib/user.dart': after.replaceAll('\n', '\r\n'),
      });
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
        check(deleteDead('${comment}library;\n$code').changes).isEmpty;
      });
    }
  });

  test('a string that looks like a doc import is not one', () {
    const source = '''
const s = """
/// @docImport 'dead.dart';
""";
''';
    final (:changes, :result) = deleteDead(source);
    check(changes).deepEquals({'lib/dead.dart': null});
    check(result.deletedFiles.single.unlinkedFrom).isEmpty;
  });

  test('an empty file can have a doc import of itself', () {
    check(
      deleteDead(
        code,
        dead: '''
/// @docImport 'dead.dart';
library;
''',
      ).changes,
    ).deepEquals({'lib/dead.dart': null});
  });
}
