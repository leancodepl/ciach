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

import 'package:checks/checks.dart';
import 'package:ciach/src/source/list_entries.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:test/scaffolding.dart';

import '../support/parsed_file.dart';
import '../support/removal.dart';

void main() {
  late Directory tempDir;

  setUpAll(() => tempDir = .systemTemp.createTempSync('ciach_list_entries_'));
  tearDownAll(() => tempDir.deleteSync(recursive: true));

  /// Returns the parameter or argument list of [file] that starts with the
  /// `(` after [before].
  ListEntries listAfter(ParsedFile file, String before) {
    final open = file.sources.tokenAt(
      file.path,
      file.positionOf('(', after: before),
    )!;
    return open.partner?.next?.lexeme == '{'
        ? file.sources.parameterEntriesOf(file.path, open)
        : file.sources.argumentEntriesOf(file.path, open);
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
      check(
        removeEntries(source, 'f', {0}),
      ).equals('void f(int b, int c) {}\n');
      check(
        removeEntries(source, 'f', {1}),
      ).equals('void f(int a, int c) {}\n');
      check(
        removeEntries(source, 'f', {2}),
      ).equals('void f(int a, int b) {}\n');
    });

    test('loses two neighboring parameters, or all of them', () {
      check(removeEntries(source, 'f', {1, 2})).equals('void f(int a) {}\n');
      check(removeEntries(source, 'f', {0, 1, 2})).equals('void f() {}\n');
    });

    test('keeps the brackets of a group that keeps a parameter', () {
      const optional = 'void f(int a, [int b = 0, int c = 0]) {}\n';
      check(
        removeEntries(optional, 'f', {1}),
      ).equals('void f(int a, [int c = 0]) {}\n');
      check(
        removeEntries(optional, 'f', {2}),
      ).equals('void f(int a, [int b = 0]) {}\n');
      check(
        removeEntries(optional, 'f', {0}),
      ).equals('void f([int b = 0, int c = 0]) {}\n');
    });

    test('loses a group with its brackets when all of its parameters go', () {
      check(
        removeEntries('void f(int a, [int b = 0, int c = 0]) {}\n', 'f', {
          1,
          2,
        }),
      ).equals('void f(int a) {}\n');
      check(
        removeEntries('void f({required int a, int b = 0}) {}\n', 'f', {0, 1}),
      ).equals('void f() {}\n');
    });

    test('with a trailing comma, loses whole lines', () {
      const multiLine = '''
void f(
  int a,
  int b,
) {}
''';
      check(removeEntries(multiLine, 'f', {0})).equals('''
void f(
  int b,
) {}
''');
      check(removeEntries(multiLine, 'f', {1})).equals('''
void f(
  int a,
) {}
''');
      check(removeEntries(multiLine, 'f', {0, 1})).equals('void f() {}\n');
    });

    test('loses a parameter with its annotation and its default value', () {
      check(
        removeEntries('void f(int a, [@A(1, 2) int b = 0]) {}\n', 'f', {1}),
      ).equals('void f(int a) {}\n');
    });
  });

  group('an argument list', () {
    const source = '''
void f(int a, String b, {int c = 0}) {}
void use() => f(1, 'b', c: 2);
''';

    test('loses a positional or a named argument', () {
      check(removeEntries(source, '=> f', {1})).equals('''
void f(int a, String b, {int c = 0}) {}
void use() => f(1, c: 2);
''');
      check(removeEntries(source, '=> f', {2})).equals('''
void f(int a, String b, {int c = 0}) {}
void use() => f(1, 'b');
''');
    });

    test('loses an argument that has no semantic token', () {
      check(
        removeEntries('final a = f(1, [], {}, 2);\n', 'f', {1, 2}),
      ).equals('final a = f(1, 2);\n');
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
    check({
      for (final source in expected.keys)
        source: listAfter(
          .new(source.endsWith('{}') ? source : 'final a = $source'),
          'f',
        ).hasCommentBetween,
    }).deepEquals(expected);
  });
}
