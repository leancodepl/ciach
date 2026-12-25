/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/source/clause_entries.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart' show Position;
import 'package:test/scaffolding.dart';

import '../support/parsed_file.dart';

void main() {
  /// Checks what each source becomes after the removal of the named entries
  /// from the clause that they are in.
  void checkRemoval(Map<(String, List<String>), String> expected) {
    String remove(String source, List<String> names) {
      final file = ParsedFile(source);
      final removals = file.sources.clauseCuts([
        for (final name in names)
          file.sources.clauseEntryAt(file.reference(name))!,
      ], p.dirname(file.path));
      return file.withoutCuts({
        for (final removal in removals.values) removal.range: removal.cut,
      }, kind: clauseCutKind);
    }

    check({
      for (final (source, names) in expected.keys)
        (source, names): remove(source, names),
    }).deepEquals(expected);
  }

  test('removes entries together with a comma', () {
    checkRemoval(const {
      ('class A with C, D, E {}', ['C', 'D']): 'class A with E {}',
      ('abstract class A implements Comparable<A>, C, D {}', ['C', 'D']):
          'abstract class A implements Comparable<A> {}',
      ('class A with C, G<List<int>> {}', ['G']): 'class A with C {}',
    });
  });

  test('removes the whole clause when every entry goes', () {
    checkRemoval(const {
      ('class A extends B with C {}', ['C']): 'class A extends B {}',
      ('class A with C, D implements E {}', ['C', 'D']):
          'class A implements E {}',
      ('class A extends B /* note */ with C {}', ['C']):
          'class A extends B /* note */ {}',
    });
  });

  test('keeps a line comment out of the code when the clause goes', () {
    checkRemoval(const {
      ('class A extends B // note\n    with C {}', ['C']):
          'class A extends B // note\n {}',
    });
  });

  test('keeps at least one mixin of a mixin application class', () {
    checkRemoval(const {
      ('class A = B with C, D;', ['C']): 'class A = B with D;',
      ('class A = B with C, D;', ['C', 'D']): 'class A = B with C, D;',
    });
  });

  test('removes entries separated by a comment and line breaks', () {
    checkRemoval(const {
      (
        '''
abstract class A
    implements
        C, // the first
        D,
        E {}
''',
        ['C', 'E'],
      ): '''
abstract class A
    implements
        D {}
''',
    });
  });

  test(
    '`clauseEntryAt` finds the entries of `with` and `implements` clauses, and which clause must keep one',
    () {
      const twoClasses = 'class A = B with C; class F extends B with D {}';
      const expected = {
        (twoClasses, 'C'): true,
        (twoClasses, 'D'): false,
        ('abstract class A implements Comparable<C> {}', 'C'): null,
        ('class A extends B {}', 'B'): null,
        // The syntax is unknown after an unclosed bracket.
        ('class A with C { int (; }', 'C'): null,
      };
      check({
        for (final (source, name) in expected.keys)
          (source, name): ParsedFile(source)
              .let((file) => file.sources.clauseEntryAt(file.reference(name)))
              ?.keepsOne,
      }).deepEquals(expected);
    },
  );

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
