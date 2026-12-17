/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/removal.dart';

/// The `//` comments on the lines above removed code: which ones go with it,
/// and which ones stay and are reported.
void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = .systemTemp.createTempSync('ciach_remover_comments_test_');
  });

  tearDown(() {
    tempDir.deleteSync(recursive: true);
  });

  /// Writes [content] to `lib.dart`, removes [decls], and checks that the
  /// file then holds [leaves] and that the comment blocks that stay start on
  /// [keptCommentLines].
  void expectRemoval(
    String content,
    List<UnusedDeclaration> decls, {
    required String leaves,
    required List<int> keptCommentLines,
  }) {
    final file = File(p.join(tempDir.path, 'lib.dart'))
      ..writeAsStringSync(content);
    final result = removeDeclarations(decls, tempDir.path);
    expect(file.readAsStringSync(), leaves);
    expect([
      for (final left in result.leftComments) left.line,
    ], keptCommentLines);
  }

  UnusedDeclaration function(int line) =>
      decl(startLine: line, startColumn: 0, endLine: line, endColumn: 11);

  test(
    'removes an `// ignore:` comment on the first line with the code below it',
    () {
      expectRemoval(
        '''
// ignore: x
void a() {}
void b() {}
''',
        [function(1)],
        leaves: 'void b() {}\n',
        keptCommentLines: const [],
      );
    },
  );

  test('keeps a plain comment on the first line and reports it', () {
    expectRemoval(
      '''
// About a.
void a() {}
void b() {}
''',
      [function(1)],
      leaves: '// About a.\nvoid b() {}\n',
      keptCommentLines: [1],
    );
  });

  test(
    'reports only the comment block directly above, not one that a blank line separates',
    () {
      expectRemoval(
        '''
// Far.

// Near.
void a() {}
void b() {}
''',
        [function(3)],
        leaves: '''
// Far.

// Near.
void b() {}
''',
        keptCommentLines: [3],
      );
    },
  );

  test(
    'reports a comment that starts right where the code removed above it ends',
    () {
      expectRemoval(
        '''
void a() {}
// About b.
void b() {}
void c() {}
''',
        [function(0), function(2)],
        leaves: '// About b.\nvoid c() {}\n',
        keptCommentLines: [1],
      );
    },
  );
}
