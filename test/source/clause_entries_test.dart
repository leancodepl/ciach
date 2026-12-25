/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/source/clause_entries.dart';
import 'package:pro_lsp/pro_lsp.dart' show Position;
import 'package:test/test.dart';

import '../support/parsed_file.dart';
import '../support/removal.dart';

void main() {
  late Directory tempDir;

  setUpAll(() => tempDir = .systemTemp.createTempSync('ciach_clauses_'));
  tearDownAll(() => tempDir.deleteSync(recursive: true));

  /// Returns the clause entries for [names], searched for in [file] after the
  /// text [clause].
  List<ClauseEntry?> entriesIn(
    ParsedFile file,
    String clause,
    List<String> names,
  ) => [
    for (final name in names)
      file.sources.clauseEntryAt(file.reference(name, after: clause)),
  ];

  /// Returns [source] after removing the [cut] names from the clause that
  /// starts with [clause].
  String cutFrom(String source, String clause, List<String> cut) {
    final file = ParsedFile(source);
    final entries = entriesIn(file, clause, cut);
    expect(entries, everyElement(isNotNull));
    final removals = file.sources
        .clauseCuts(entries.nonNulls, tempDir.path)
        .values;
    return removeFrom(tempDir, source, [
      for (final removal in removals.toSet())
        decl(
          startLine: removal.range.startLine,
          startColumn: removal.range.startColumn,
          endLine: removal.range.endLine,
          endColumn: removal.range.endColumn,
          kind: removal.kind,
          cut: removal.cut,
        ),
    ]);
  }

  const types = '''
class B {}
mixin C {}
mixin D {}
mixin E {}
''';

  test('keeps a line comment out of the code when the clause goes', () {
    expect(
      cutFrom('${types}class A extends B // note\n    with C {}\n', 'with ', [
        'C',
      ]),
      '${types}class A extends B // note\n {}\n',
    );
  });

  test('removes the space before the clause after a block comment', () {
    expect(
      cutFrom('${types}class A extends B /* note */ with C {}\n', 'with ', [
        'C',
      ]),
      '${types}class A extends B /* note */ {}\n',
    );
  });

  test('removes the only entry together with the keyword', () {
    expect(
      cutFrom('${types}class A extends B with C {}\n', 'with ', ['C']),
      '${types}class A extends B {}\n',
    );
  });

  test('removes entries together with the comma after them', () {
    expect(
      cutFrom('${types}class A with C, D, E {}\n', 'with ', ['C', 'D']),
      '${types}class A with E {}\n',
    );
  });

  test('removes entries at the end together with the comma before them', () {
    expect(
      cutFrom(
        '${types}abstract class A implements Comparable<A>, C, D {}\n',
        'implements',
        ['C', 'D'],
      ),
      '${types}abstract class A implements Comparable<A> {}\n',
    );
  });

  test('removes the whole clause when every entry goes', () {
    expect(
      cutFrom('${types}class A with C, D implements E {}\n', 'with ', [
        'C',
        'D',
      ]),
      '${types}class A implements E {}\n',
    );
  });

  test('keeps at least one mixin of a mixin application class', () {
    expect(
      cutFrom('${types}class A = B with C, D;\n', 'with ', ['C']),
      '${types}class A = B with D;\n',
    );
    expect(
      cutFrom('${types}class A = B with C, D;\n', 'with ', ['C', 'D']),
      '${types}class A = B with C, D;\n',
    );
  });

  test('removes entries separated by a comment and line breaks', () {
    expect(
      cutFrom(
        '''
${types}abstract class A
    implements
        C, // the first
        D,
        E {}
''',
        'implements',
        ['C', 'E'],
      ),
      '''
${types}abstract class A
    implements
        D {}
''',
    );
  });

  test('tells whether a clause belongs to a mixin application class', () {
    const source =
        '''
${types}class A = B with C;
class F extends B with C {}
''';
    final file = ParsedFile(source);
    final aliased = entriesIn(file, 'class A = B with ', ['C']);
    final extended = entriesIn(file, 'class F extends B with ', ['C']);

    expect(aliased.single?.keepsOne, isTrue);
    expect(extended.single?.keepsOne, isFalse);
  });

  test('removes a generic entry together with its type arguments', () {
    expect(
      cutFrom(
        '${types}mixin G<T> {}\nclass A with C, G<List<int>> {}\n',
        'with ',
        ['G'],
      ),
      '${types}mixin G<T> {}\nclass A with C {}\n',
    );
  });

  test('returns no entry for a type argument of a clause entry', () {
    final entries = entriesIn(
      .new('${types}abstract class A implements Comparable<C> {}\n'),
      'implements',
      ['C'],
    );

    expect(entries.single, isNull);
  });

  test(
    'returns no entry for a type named outside a with or implements clause',
    () {
      final entries = entriesIn(
        .new('${types}class A extends B {}\n'),
        'extends',
        ['B'],
      );

      expect(entries.single, isNull);
    },
  );

  test('returns no entry in a file with an unclosed bracket', () {
    expect(entriesIn(.new('class A with C { int (; }'), 'with ', ['C']), [
      null,
    ]);
  });

  test('`mixinsAfter` returns the later mixins of a `with` clause', () {
    final file = ParsedFile(
      'class A = p.B<B> with C, /* D */ p.D<C>, E implements C, D;',
    );
    List<Position> after(String clause, String name) => file.sources
        .mixinsAfter(file.path, file.positionOf(name, after: clause))
        .toList();
    expect(after('with ', 'C'), [
      file.positionOf('D', after: '*/ p.'),
      file.positionOf('E', after: 'with '),
    ]);
    expect(after('with ', 'E'), isEmpty);
    expect(after('implements ', 'C'), isEmpty);
  });
}
