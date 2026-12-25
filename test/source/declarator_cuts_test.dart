/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/source/declarator_cuts.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;
import 'package:test/scaffolding.dart';

import '../support/parsed_file.dart';

void main() {
  /// Checks what each source becomes after the removal of the named variables.
  void checkRemoval(Map<(String, List<String>), String> expected) {
    String remove(String source, List<String> names) {
      final file = ParsedFile(source);
      final removed = {
        for (final Location(:range) in names.map(file.reference))
          range.toDeclarationRange: (path: file.path, name: range.start),
      };
      final cuts = file.sources.declaratorCuts(removed.values);
      return file.withoutCuts(
        removed.map((range, declarator) => .new(range, cuts[declarator])),
        kind: .variable,
      );
    }

    check({
      for (final (source, names) in expected.keys)
        (source, names): remove(source, names),
    }).deepEquals(expected);
  }

  test(
    'removes the whole statement with its doc comment and annotation when every declarator goes',
    () {
      checkRemoval(const {
        (
          '''
class C {
  /// Doc.
  @Deprecated('x')
  int a = 1, /* why */ b = 2;
  int kept = 0;
}
''',
          ['a', 'b'],
        ): '''
class C {
  int kept = 0;
}
''',
      });
    },
  );

  test('has no cut for a declarator in a file with an unclosed bracket', () {
    final file = ParsedFile('int a = 1, b = (;');
    final declarator = (path: file.path, name: file.positionOf('a'));
    check(file.sources.declaratorCuts([declarator])).isEmpty;
  });

  test('takes the comma after a declarator, or before the last one', () {
    const source = 'var a = 1, b = 2, c = 3;\n';
    checkRemoval(const {
      (source, ['a']): 'var b = 2, c = 3;\n',
      (source, ['b']): 'var a = 1, c = 3;\n',
      (source, ['c']): 'var a = 1, b = 2;\n',
      (source, ['b', 'c']): 'var a = 1;\n',
    });
  });

  test('handles comments between and after variables', () {
    checkRemoval(const {
      (
        '''
class C {
  int g = 1, // first
      h = 2;
  int i = 1 /* ; */, j = 2;
}
''',
        ['g', 'h', 'i', 'j'],
      ): '''
class C {
}
''',
    });
  });

  test('cuts a declarator from a statement split over lines', () {
    checkRemoval(const {
      (
        '''
class C {
  final int
      e = 1,
      f = 2;
}
''',
        ['f'],
      ): '''
class C {
  final int
      e = 1;
}
''',
    });
  });

  test('does not take a closure parameter for a variable', () {
    checkRemoval(const {
      ('var a = 1, b = [1].map((x) => x).length;\n', ['a']):
          'var b = [1].map((x) => x).length;\n',
    });
  });
}
