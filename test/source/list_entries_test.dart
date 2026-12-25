/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'dart:io';

import 'package:analyzer/dart/ast/ast.dart';
import 'package:ciach/src/source/list_entries.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:test/test.dart';

import '../support/parsed_file.dart';
import '../support/removal.dart';

void main() {
  late Directory tempDir;

  setUpAll(() => tempDir = .systemTemp.createTempSync('ciach_list_entries_'));
  tearDownAll(() => tempDir.deleteSync(recursive: true));

  /// Returns the parameter or argument list of [file] that starts with the
  /// `(` after [before].
  ListEntries listAfter(ParsedFile file, String before) {
    final open = file.positionOf('(', after: before);
    return switch (file.sources.nodeAt(file.path, open)) {
      final FormalParameterList list => file.sources.parameterEntriesOf(
        file.path,
        list,
      ),
      final ArgumentList list => file.sources.argumentEntriesOf(
        file.path,
        list,
      ),
      final node => throw StateError('$node is no list'),
    };
  }

  /// Returns [source] without the entries at [removed] of the list that
  /// starts with the `(` after [before].
  String removeEntries(String source, String before, Set<int> removed) {
    final list = listAfter(.new(source), before);
    final cuts = list.removalRanges(removed);
    return removeFrom(tempDir, source, [
      for (final i in removed)
        decl(
          startLine: list.entries[i].start.line,
          startColumn: list.entries[i].start.character,
          endLine: list.entries[i].end.line,
          endColumn: list.entries[i].end.character,
          cut: cuts[i]!.toDeclarationRange,
        ),
    ]);
  }

  group('a parameter list', () {
    const source = 'void f(int a, int b, int c) {}\n';

    test('loses its first, a middle or its last parameter', () {
      expect(removeEntries(source, 'f', {0}), 'void f(int b, int c) {}\n');
      expect(removeEntries(source, 'f', {1}), 'void f(int a, int c) {}\n');
      expect(removeEntries(source, 'f', {2}), 'void f(int a, int b) {}\n');
    });

    test('loses two neighboring parameters, or all of them', () {
      expect(removeEntries(source, 'f', {1, 2}), 'void f(int a) {}\n');
      expect(removeEntries(source, 'f', {0, 1, 2}), 'void f() {}\n');
    });

    test('keeps the brackets of a group that keeps a parameter', () {
      const optional = 'void f(int a, [int b = 0, int c = 0]) {}\n';
      expect(
        removeEntries(optional, 'f', {1}),
        'void f(int a, [int c = 0]) {}\n',
      );
      expect(
        removeEntries(optional, 'f', {2}),
        'void f(int a, [int b = 0]) {}\n',
      );
      expect(
        removeEntries(optional, 'f', {0}),
        'void f([int b = 0, int c = 0]) {}\n',
      );
    });

    test('loses a group with its brackets when all of its parameters go', () {
      expect(
        removeEntries('void f(int a, [int b = 0, int c = 0]) {}\n', 'f', {
          1,
          2,
        }),
        'void f(int a) {}\n',
      );
      expect(
        removeEntries('void f({required int a, int b = 0}) {}\n', 'f', {0, 1}),
        'void f() {}\n',
      );
    });

    test('with a trailing comma, loses whole lines', () {
      const multiLine = '''
void f(
  int a,
  int b,
) {}
''';
      expect(removeEntries(multiLine, 'f', {0}), '''
void f(
  int b,
) {}
''');
      expect(removeEntries(multiLine, 'f', {1}), '''
void f(
  int a,
) {}
''');
      expect(removeEntries(multiLine, 'f', {0, 1}), 'void f() {}\n');
    });

    test('loses a parameter with its annotation and its default value', () {
      expect(
        removeEntries('void f(int a, [@A(1, 2) int b = 0]) {}\n', 'f', {1}),
        'void f(int a) {}\n',
      );
    });
  });

  group('an argument list', () {
    const source = '''
void f(int a, String b, {int c = 0}) {}
void use() => f(1, 'b', c: 2);
''';

    test('loses a positional or a named argument', () {
      expect(removeEntries(source, '=> f', {1}), '''
void f(int a, String b, {int c = 0}) {}
void use() => f(1, c: 2);
''');
      expect(removeEntries(source, '=> f', {2}), '''
void f(int a, String b, {int c = 0}) {}
void use() => f(1, 'b');
''');
    });

    test('loses an argument that has no semantic token', () {
      expect(
        removeEntries('final a = f(1, [], {}, 2);\n', 'f', {1, 2}),
        'final a = f(1, 2);\n',
      );
    });
  });

  test('`hasCommentBetween` is true for a comment outside the entries', () {
    const expected = {
      'f(1, g(/* b */ 2));': false,
      'f(1, /* b */ 2);': true,
      'f(1, 2 // b\n);': true,
      'f(/* b */ 1);': true,
      'f(1); // b\n': false,
      'f(int a, /* b */ int b) {}': true,
      'f(int a, [/* b */ int b = 0]) {}': true,
      'f(/// Doc.\nint a, int /* b */ b) {}': false,
    };
    expect({
      for (final source in expected.keys)
        source: listAfter(
          .new(source.endsWith('{}') ? source : 'final a = $source'),
          'f',
        ).hasCommentBetween,
    }, expected);
  });
}
