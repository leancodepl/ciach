@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/source/declarator_cuts.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show Position;
import 'package:test/scaffolding.dart';

import '../support/removal.dart';
import '../support/temp_dir.dart';

/// Removes fields and top-level variables with cuts worked out from a real
/// analysis server.
void main() {
  late Directory tempDir;
  late LspClient client;
  var files = 0;

  setUpAll(() async {
    tempDir = createTempDir();
    client = await LspClient.start();
    addTearDown(client.dispose);
    await client.initialize(tempDir.uri);
    await client.waitForAnalysisComplete();
  });

  /// Writes [source] to a new file, removes the variables named [names] from it
  /// as `--remove` would, and returns the result.
  Future<String> remove(String source, List<String> names) async {
    final path = p.join(tempDir.path, 'lib${files++}.dart');
    File(path).writeAsStringSync(source);
    client.didOpen(File(path).uri, source);
    final sources = SourceIndex()..cacheLines(path, source.split('\n'));
    final tokens = await sources.semanticTokensOf(client, path);
    final fetch = ReferenceFetch(
      options: .new(rootPath: tempDir.path),
      sources: sources,
    );
    final removed = [
      for (final name in names)
        (
          path: path,
          name: tokens
              .firstWhere(
                (token) =>
                    token.text == name &&
                    token.modifiers.contains('declaration'),
              )
              .start,
        ),
    ];
    // Fetch selection ranges the way the settler does: first at the removed
    // names, then at the other names in their statements.
    await fetch.fetchSelectionRanges(client, {
      path: {for (final declarator in removed) declarator.name},
    });
    await fetch.fetchSelectionRangesAt(
      client,
      sources.otherDeclaratorNames(removed),
    );
    final cuts = sources.declaratorCuts(removed);
    removeDeclarations([
      for (final declarator in removed)
        decl(
          startLine: declarator.name.line,
          startColumn: declarator.name.character,
          endLine: declarator.name.line,
          endColumn: declarator.name.character + 1,
          kind: .variable,
          cut: cuts[declarator],
          filePath: p.basename(path),
        ),
    ], tempDir.path);
    return File(path).readAsStringSync();
  }

  test(
    'removes the whole statement with its doc comment and annotation when every declarator goes',
    () async {
      check(
        await remove(
          '''
class C {
  /// Doc.
  @Deprecated('x')
  int a = 1, /* why */ b = 2;
  int kept = 0;
}
''',
          ['a', 'b'],
        ),
      ).equals('''
class C {
  int kept = 0;
}
''');
    },
  );

  test('has no cut for a declarator without a selection range', () {
    const declarator = (path: '/a.dart', name: Position(line: 0, character: 4));
    check(
      SourceIndex().declaratorCuts([declarator]),
    ).deepEquals({declarator: null});
  });

  test('takes the comma after a declarator, or before the last one', () async {
    const source = 'var a = 1, b = 2, c = 3;\n';
    check(await remove(source, ['a'])).equals('var b = 2, c = 3;\n');
    check(await remove(source, ['b'])).equals('var a = 1, c = 3;\n');
    check(await remove(source, ['c'])).equals('var a = 1, b = 2;\n');
    check(await remove(source, ['b', 'c'])).equals('var a = 1;\n');
  });

  test('handles comments between and after variables', () async {
    check(
      await remove(
        '''
class C {
  int g = 1, // first
      h = 2;
  int i = 1 /* ; */, j = 2;
}
''',
        ['g', 'h', 'i', 'j'],
      ),
    ).equals('''
class C {
}
''');
  });

  test('cuts a declarator from a statement split over lines', () async {
    check(
      await remove(
        '''
class C {
  final int
      e = 1,
      f = 2;
}
''',
        ['f'],
      ),
    ).equals('''
class C {
  final int
      e = 1;
}
''');
  });

  test('does not take a closure parameter for a variable', () async {
    check(
      await remove('var a = 1, b = [1].map((x) => x).length;\n', ['a']),
    ).equals('var b = [1].map((x) => x).length;\n');
  });
}
