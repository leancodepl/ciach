/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/source/list_entries.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show Range;
import 'package:test/scaffolding.dart';

import '../support/removal.dart';
import '../support/temp_dir.dart';

/// Reads the entries of parameter and argument lists as the analysis server
/// sees them, and removes some of them with `--remove`.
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

  /// Returns [source] without the entries at [removed] of the list that
  /// starts with the `(` at the end of [before], or `null` when its entries
  /// can't be read.
  Future<String?> removeEntries(
    String source,
    String before,
    Set<int> removed, {
    bool isParameterList = true,
  }) async {
    final path = p.join(tempDir.path, 'lib${files++}.dart');
    File(path).writeAsStringSync(source);
    client.didOpen(File(path).uri, source);
    final sources = SourceIndex()..cacheLines(path, source.split('\n'));
    final tokens = await sources.semanticTokensOf(client, path);
    final open = source.indexOf(before) + before.length - 1;
    var depth = 0;
    var close = open;
    do {
      depth += switch (source[close]) {
        '(' => 1,
        ')' => -1,
        _ => 0,
      };
      close++;
    } while (depth > 0);
    final list = Range(
      start: sources.positionOf(path, open),
      end: sources.positionOf(path, close),
    );
    await ReferenceFetch(
      options: .new(rootPath: tempDir.path),
      sources: sources,
    ).fetchSelectionRanges(client, {
      path: {
        for (final token in tokens.where(
          (t) => list.contains(t.start) && t.start != list.start,
        ))
          token.start,
      },
    });
    final entries = sources.entriesOf(
      path,
      list,
      isParameterList: isParameterList,
    );
    if (entries == null) {
      return null;
    }
    final cuts = removalRanges(list, entries, removed);
    return removeFrom(tempDir, source, [
      for (final i in removed)
        decl(
          startLine: entries[i].range.start.line,
          startColumn: entries[i].range.start.character,
          endLine: entries[i].range.end.line,
          endColumn: entries[i].range.end.character,
          cut: cuts[i]!.toDeclarationRange,
        ),
    ]);
  }

  group('a parameter list', () {
    const source = 'void f(int a, int b, int c) {}\n';

    test('loses its first, a middle or its last parameter', () async {
      check(
        await removeEntries(source, 'f(', {0}),
      ).equals('void f(int b, int c) {}\n');
      check(
        await removeEntries(source, 'f(', {1}),
      ).equals('void f(int a, int c) {}\n');
      check(
        await removeEntries(source, 'f(', {2}),
      ).equals('void f(int a, int b) {}\n');
    });

    test('loses two neighboring parameters, or all of them', () async {
      check(
        await removeEntries(source, 'f(', {1, 2}),
      ).equals('void f(int a) {}\n');
      check(
        await removeEntries(source, 'f(', {0, 1, 2}),
      ).equals('void f() {}\n');
    });

    test('keeps the brackets of a group that keeps a parameter', () async {
      const optional = 'void f(int a, [int b = 0, int c = 0]) {}\n';
      check(
        await removeEntries(optional, 'f(', {1}),
      ).equals('void f(int a, [int c = 0]) {}\n');
      check(
        await removeEntries(optional, 'f(', {2}),
      ).equals('void f(int a, [int b = 0]) {}\n');
      check(
        await removeEntries(optional, 'f(', {0}),
      ).equals('void f([int b = 0, int c = 0]) {}\n');
    });

    test(
      'loses a group with its brackets when all of its parameters go',
      () async {
        check(
          await removeEntries(
            'void f(int a, [int b = 0, int c = 0]) {}\n',
            'f(',
            {1, 2},
          ),
        ).equals('void f(int a) {}\n');
        check(
          await removeEntries(
            'void f({required int a, int b = 0}) {}\n',
            'f(',
            {0, 1},
          ),
        ).equals('void f() {}\n');
      },
    );

    test('with a trailing comma, loses whole lines', () async {
      const multiLine = '''
void f(
  int a,
  int b,
) {}
''';
      check(await removeEntries(multiLine, 'f(', {0})).equals('''
void f(
  int b,
) {}
''');
      check(await removeEntries(multiLine, 'f(', {1})).equals('''
void f(
  int a,
) {}
''');
      check(
        await removeEntries(multiLine, 'f(', {0, 1}),
      ).equals('void f() {}\n');
    });

    test('with a comment between two parameters, has no entries', () {
      return check(
        removeEntries('void f(int a, /* b */ int b) {}\n', 'f(', {0}),
      ).completes(.it()..isNull);
    });
  });

  group('an argument list', () {
    const source = '''
void f(int a, String b, {int c = 0}) {}
void use() => f(1, 'b', c: 2);
''';

    test('loses a positional or a named argument', () async {
      check(
        await removeEntries(source, '=> f(', {1}, isParameterList: false),
      ).equals('''
void f(int a, String b, {int c = 0}) {}
void use() => f(1, c: 2);
''');
      check(
        await removeEntries(source, '=> f(', {2}, isParameterList: false),
      ).equals('''
void f(int a, String b, {int c = 0}) {}
void use() => f(1, 'b');
''');
    });

    test('with an argument that has no token, has no entries', () {
      return check(
        removeEntries(
          'void f(int a, List<int> b, int c) {}\nvoid use() => f(1, [], 2);\n',
          '=> f(',
          {0},
          isParameterList: false,
        ),
      ).completes(.it()..isNull);
    });

    test('with brackets, as of a parameter group, has no entries', () {
      return check(
        removeEntries(
          'void f(int a, Set<int> b) {}\nvoid use() => f(1, {});\n',
          '=> f(',
          {0},
          isParameterList: false,
        ),
      ).completes(.it()..isNull);
    });
  });
}
