/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/source/clause_entries.dart';
import 'package:pro_lsp/pro_lsp.dart' show Position;
import 'package:test/scaffolding.dart';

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
    check(entries).every(.it()..isNotNull());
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
    check(
      cutFrom('${types}class A extends B // note\n    with C {}\n', 'with ', [
        'C',
      ]),
    ).equals('${types}class A extends B // note\n {}\n');
  });

  test('removes the space before the clause after a block comment', () {
    check(
      cutFrom('${types}class A extends B /* note */ with C {}\n', 'with ', [
        'C',
      ]),
    ).equals('${types}class A extends B /* note */ {}\n');
  });

  test('removes the only entry together with the keyword', () {
    check(
      cutFrom('${types}class A extends B with C {}\n', 'with ', ['C']),
    ).equals('${types}class A extends B {}\n');
  });

  test('removes entries together with the comma after them', () {
    check(
      cutFrom('${types}class A with C, D, E {}\n', 'with ', ['C', 'D']),
    ).equals('${types}class A with E {}\n');
  });

  test('removes entries at the end together with the comma before them', () {
    check(
      cutFrom(
        '${types}abstract class A implements Comparable<A>, C, D {}\n',
        'implements',
        ['C', 'D'],
      ),
    ).equals('${types}abstract class A implements Comparable<A> {}\n');
  });

  test('removes the whole clause when every entry goes', () {
    check(
      cutFrom('${types}class A with C, D implements E {}\n', 'with ', [
        'C',
        'D',
      ]),
    ).equals('${types}class A implements E {}\n');
  });

  test('keeps at least one mixin of a mixin application class', () {
    check(
      cutFrom('${types}class A = B with C, D;\n', 'with ', ['C']),
    ).equals('${types}class A = B with D;\n');
    check(
      cutFrom('${types}class A = B with C, D;\n', 'with ', ['C', 'D']),
    ).equals('${types}class A = B with C, D;\n');
  });

  test('removes entries separated by a comment and line breaks', () {
    check(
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
    ).equals('''
${types}abstract class A
    implements
        D {}
''');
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

    check(aliased.single?.keepsOne).equals(true);
    check(extended.single?.keepsOne).equals(false);
  });

  test('removes a generic entry together with its type arguments', () {
    check(
      cutFrom(
        '${types}mixin G<T> {}\nclass A with C, G<List<int>> {}\n',
        'with ',
        ['G'],
      ),
    ).equals('${types}mixin G<T> {}\nclass A with C {}\n');
  });

  test('returns no entry for a type argument of a clause entry', () {
    final entries = entriesIn(
      .new('${types}abstract class A implements Comparable<C> {}\n'),
      'implements',
      ['C'],
    );

    check(entries.single).isNull;
  });

  test(
    'returns no entry for a type named outside a with or implements clause',
    () {
      final entries = entriesIn(
        .new('${types}class A extends B {}\n'),
        'extends',
        ['B'],
      );

      check(entries.single).isNull;
    },
  );

  test('returns no entry in a file with an unclosed bracket', () {
    check(
      entriesIn(.new('class A with C { int (; }'), 'with ', ['C']),
    ).deepEquals([null]);
  });

  test('`mixinsAfter` returns the later mixins of a `with` clause', () {
    final file = ParsedFile(
      'class A = p.B<B> with C, /* D */ p.D<C>, E implements C, D;',
    );
    List<Position> after(String clause, String name) => file.sources
        .mixinsAfter(file.path, file.positionOf(name, after: clause))
        .toList();
    check(after('with ', 'C')).deepEquals([
      file.positionOf('D', after: '*/ p.'),
      file.positionOf('E', after: 'with '),
    ]);
    check(after('with ', 'E')).isEmpty;
    check(after('implements ', 'C')).isEmpty;
  });
}
