/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/source/list_entries.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:test/scaffolding.dart';

import '../support/parsed_file.dart';

void main() {
  /// Returns the parameter or argument list that starts with the first `(` of
  /// [file].
  ListEntries listIn(ParsedFile file) {
    final open = file.sources.tokenAt(file.path, file.positionOf('('))!;
    return open.partner?.next?.lexeme == '{'
        ? file.sources.parameterEntriesOf(file.path, open)
        : file.sources.argumentEntriesOf(file.path, open);
  }

  /// Checks what each source becomes after the removal of the entries at the
  /// given indices from the list that starts with its first `(`.
  void checkRemoval(Map<(String, Set<int>), String> expected) {
    String remove(String source, Set<int> removed) {
      final file = ParsedFile(source);
      final list = listIn(file);
      final entries = {for (final i in removed) list.entries[i]};
      final cuts = list.removalRanges(entries);
      return file.withoutCuts({
        for (final entry in entries)
          list.rangeOf(entry).toDeclarationRange:
              cuts[entry]!.toDeclarationRange,
      });
    }

    check({
      for (final (source, removed) in expected.keys)
        (source, removed): remove(source, removed),
    }).deepEquals(expected);
  }

  group('a parameter list', () {
    test('loses parameters with their commas', () {
      const source = 'void f(int a, int b, int c) {}\n';
      checkRemoval(const {
        (source, {0}): 'void f(int b, int c) {}\n',
        (source, {1}): 'void f(int a, int c) {}\n',
        (source, {2}): 'void f(int a, int b) {}\n',
        (source, {1, 2}): 'void f(int a) {}\n',
        (source, {0, 1, 2}): 'void f() {}\n',
      });
    });

    test('loses the brackets of a group when all of its parameters go', () {
      const optional = 'void f(int a, [int b = 0, int c = 0]) {}\n';
      checkRemoval(const {
        (optional, {0}): 'void f([int b = 0, int c = 0]) {}\n',
        (optional, {1}): 'void f(int a, [int c = 0]) {}\n',
        (optional, {2}): 'void f(int a, [int b = 0]) {}\n',
        (optional, {1, 2}): 'void f(int a) {}\n',
        ('void f({required int a, int b = 0}) {}\n', {0, 1}): 'void f() {}\n',
      });
    });

    test('with a trailing comma, loses whole lines', () {
      const source = '''
void f(
  int a,
  int b,
) {}
''';
      checkRemoval(const {
        (source, {0}): '''
void f(
  int b,
) {}
''',
        (source, {1}): '''
void f(
  int a,
) {}
''',
        (source, {0, 1}): 'void f() {}\n',
      });
    });

    test('loses a parameter with its annotation and its default value', () {
      checkRemoval(const {
        ('void f(int a, [@A(1, 2) int b = 0]) {}\n', {1}): 'void f(int a) {}\n',
      });
    });
  });

  test('an argument list loses arguments with their commas', () {
    const source = "final a = f(1, 'b', c: 2);\n";
    checkRemoval(const {
      (source, {1}): 'final a = f(1, c: 2);\n',
      (source, {2}): "final a = f(1, 'b');\n",
      // The server has no semantic tokens for `[]` and `{}`.
      ('final a = f(1, [], {}, 2);\n', {1, 2}): 'final a = f(1, 2);\n',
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
        source: listIn(.new(source)).hasCommentBetween,
    }).deepEquals(expected);
  });
}
