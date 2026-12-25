/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/source/declarator_cuts.dart';
import 'package:test/scaffolding.dart';

import '../support/parsed_file.dart';
import '../support/removal.dart';

void main() {
  late Directory tempDir;

  setUpAll(
    () => tempDir = .systemTemp.createTempSync('ciach_declarator_cuts_'),
  );
  tearDownAll(() => tempDir.deleteSync(recursive: true));

  /// Removes the variables named [names], each before its ` =`, from [source]
  /// as `--remove` would, and returns the result.
  String remove(String source, List<String> names) {
    final file = ParsedFile(source);
    final removed = [
      for (final name in names)
        (path: file.path, name: file.positionOf('$name = ')),
    ];
    final cuts = file.sources.declaratorCuts(removed);
    return removeFrom(tempDir, source, [
      for (final declarator in removed)
        decl(
          startLine: declarator.name.line,
          startColumn: declarator.name.character,
          endLine: declarator.name.line,
          endColumn: declarator.name.character + 1,
          kind: .variable,
          cut: cuts[declarator],
        ),
    ]);
  }

  test(
    'removes the whole statement with its doc comment and annotation when every declarator goes',
    () {
      check(
        remove(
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

  test('has no cut for a declarator in a file with an unclosed bracket', () {
    final file = ParsedFile('int a = 1, b = (;');
    final declarator = (path: file.path, name: file.positionOf('a'));
    check(file.sources.declaratorCuts([declarator])).isEmpty;
  });

  test('takes the comma after a declarator, or before the last one', () {
    const source = 'var a = 1, b = 2, c = 3;\n';
    check(remove(source, ['a'])).equals('var b = 2, c = 3;\n');
    check(remove(source, ['b'])).equals('var a = 1, c = 3;\n');
    check(remove(source, ['c'])).equals('var a = 1, b = 2;\n');
    check(remove(source, ['b', 'c'])).equals('var a = 1;\n');
  });

  test('handles comments between and after variables', () {
    check(
      remove(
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

  test('cuts a declarator from a statement split over lines', () {
    check(
      remove(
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

  test('does not take a closure parameter for a variable', () {
    check(
      remove('var a = 1, b = [1].map((x) => x).length;\n', ['a']),
    ).equals('var b = [1].map((x) => x).length;\n');
  });
}
