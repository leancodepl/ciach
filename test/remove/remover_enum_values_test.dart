import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/removal.dart';
import '../support/temp_dir.dart';

/// `--remove` on enum values: the commas, `;` and members around them.
void main() {
  late Directory tempDir;

  setUp(() => tempDir = createTempDir());

  String applyRemoval(String content, List<UnusedDeclaration> decls) =>
      removeFrom(tempDir, content, decls);

  group('enum values', () {
    test('removes a middle value along with its trailing comma', () {
      const source = '''
enum Direction {
  north,
  south,
  east,
}
''';
      final result = applyRemoval(source, [
        decl(
          startLine: 2,
          startColumn: 2,
          endLine: 2,
          endColumn: 2 + 'south'.length,
          isEnumValue: true,
        ),
      ]);
      check(result)
        ..doesNotContain('south')
        ..contains('north,')
        ..contains('east,')
        ..doesNotContain(',,');
    });

    test('removes the last value when there is no trailing comma', () {
      const source = '''
enum Direction {
  north,
  south
}
''';
      final result = applyRemoval(source, [
        decl(
          startLine: 2,
          startColumn: 2,
          endLine: 2,
          endColumn: 2 + 'south'.length,
          isEnumValue: true,
        ),
      ]);
      check(result)
        ..doesNotContain('south')
        ..contains('north')
        ..doesNotContain('north,,');
      expectBalanced(result);
    });

    group('compact single-line `enum Size { small, medium, large }`', () {
      const source = 'enum Size { small, medium, large }\n';

      UnusedDeclaration valueNamed(String name) {
        final start = source.indexOf(name);
        return decl(
          startLine: 0,
          startColumn: start,
          endLine: 0,
          endColumn: start + name.length,
          isEnumValue: true,
        );
      }

      test('removes a middle value without corrupting the declaration', () {
        final result = applyRemoval(source, [valueNamed('medium')]);
        check(result)
          ..doesNotContain('medium')
          ..contains('enum Size {')
          ..contains('small')
          ..contains('large')
          ..doesNotContain(',,');
        expectBalanced(result);
      });

      test('removes the last value without corrupting the declaration', () {
        final result = applyRemoval(source, [valueNamed('large')]);
        check(result)
          ..doesNotContain('large')
          ..contains('enum Size {')
          ..contains('small')
          ..contains('medium')
          ..doesNotContain(',,');
        expectBalanced(result);
      });
    });

    group('compact single-line, removing multiple values in one pass', () {
      const source = 'enum E { a, b, c, d }\n';

      UnusedDeclaration valueNamed(String name) {
        final start = source.indexOf(name);
        return decl(
          startLine: 0,
          startColumn: start,
          endLine: 0,
          endColumn: start + name.length,
          isEnumValue: true,
        );
      }

      test('removes two non-adjacent middle values', () {
        final result = applyRemoval(source, [valueNamed('b'), valueNamed('d')]);
        check(result)
          ..contains('enum E {')
          ..contains('a')
          ..contains('c')
          ..doesNotContain('b')
          ..doesNotContain('d')
          ..doesNotContain(',,')
          ..trimmed.equals('enum E { a, c }');
        expectBalanced(result);
      });

      test('removes two adjacent middle values', () {
        final result = applyRemoval(source, [valueNamed('b'), valueNamed('c')]);
        check(result)
          ..contains('enum E {')
          ..contains('a')
          ..contains('d')
          ..doesNotContain('b')
          ..doesNotContain('c')
          ..doesNotContain(',,')
          ..trimmed.equals('enum E { a, d }');
        expectBalanced(result);
      });

      test('removes a trailing run, leaving no dangling separator comma', () {
        // Regression: removing the last values used to leave a dangling `,`.
        final result = applyRemoval(source, [valueNamed('c'), valueNamed('d')]);
        check(result)
          ..contains('enum E {')
          ..contains('a')
          ..contains('b')
          ..doesNotContain('c')
          ..doesNotContain('d')
          ..doesNotContain(',,')
          ..trimmed.equals('enum E { a, b }');
        expectBalanced(result);
      });

      test('removes a leading run, keeping the surviving values', () {
        final result = applyRemoval(source, [valueNamed('a'), valueNamed('b')]);
        check(result)
          ..contains('enum E {')
          ..contains('c')
          ..contains('d')
          ..doesNotContain('a')
          ..doesNotContain('b')
          ..doesNotContain(',,')
          ..trimmed.equals('enum E { c, d }');
        expectBalanced(result);
      });
    });

    group('compact single-line enum with a leading `///` doc comment', () {
      // The line above the values is the enum type's doc comment — it must
      // never be swept into a value's removal span.
      const source = '''
/// Doc comment on the enum type.
enum Accuracy { best, high, medium }
''';

      UnusedDeclaration valueNamed(String name) {
        final start = source.indexOf(name);
        final line = '\n'.allMatches(source.substring(0, start)).length;
        final column = start - (source.lastIndexOf('\n', start - 1) + 1);
        return decl(
          startLine: line,
          startColumn: column,
          endLine: line,
          endColumn: column + name.length,
          isEnumValue: true,
        );
      }

      test(
        'removing one value keeps the doc comment, header and kept values',
        () {
          final result = applyRemoval(source, [valueNamed('high')]);
          check(result)
            ..contains('/// Doc comment on the enum type.')
            ..contains('enum Accuracy {')
            ..contains('best')
            ..contains('medium')
            ..doesNotContain('high')
            ..doesNotContain(',,');
          expectBalanced(result);
        },
      );

      test('removing multiple values keeps the doc comment and header', () {
        final result = applyRemoval(source, [
          valueNamed('high'),
          valueNamed('medium'),
        ]);
        check(result)
          ..contains('/// Doc comment on the enum type.')
          ..contains('enum Accuracy { best }')
          ..doesNotContain('high')
          ..doesNotContain('medium')
          ..doesNotContain(',,');
        expectBalanced(result);
      });
    });

    group('compact single-line enum with a `//` line and annotation above', () {
      // The comment and annotation belong to the enum type, not a value, and
      // must survive value removal.
      const source = '''
// Ordered from least to most precise.
@immutable
enum Level { low, mid, top }
''';

      UnusedDeclaration valueNamed(String name) {
        final start = source.indexOf(' $name') + 1;
        final line = '\n'.allMatches(source.substring(0, start)).length;
        final column = start - (source.lastIndexOf('\n', start - 1) + 1);
        return decl(
          startLine: line,
          startColumn: column,
          endLine: line,
          endColumn: column + name.length,
          isEnumValue: true,
        );
      }

      test('removing values keeps the comment, annotation and header', () {
        final result = applyRemoval(source, [
          valueNamed('mid'),
          valueNamed('top'),
        ]);
        check(result)
          ..contains('// Ordered from least to most precise.')
          ..contains('@immutable')
          ..contains('enum Level { low }')
          ..doesNotContain('mid')
          ..doesNotContain('top')
          ..doesNotContain(',,');
        expectBalanced(result);
      });
    });

    group('removing every value', () {
      // NOTE: an enum with no values is invalid Dart, so removing *all* of an
      // enum's values would leave `enum Foo {}`, which won't compile. The
      // safety net that refuses this whole-enum removal lives elsewhere (the
      // `removalBlocked` guard on the empty-enum branch, PR #10), not in the
      // remover's span logic. These tests only pin down that this branch's
      // span math stays clean when it is handed every value: the values and
      // their separators come out with no leftover names, no dangling/`,,`
      // comma, and balanced braces — it just collapses to an empty body.

      test('multi-line enum collapses to an empty body', () {
        const source = '''
enum Direction {
  north,
  south,
  east,
}
''';
        UnusedDeclaration valueNamed(String name) {
          final start = source.indexOf('  $name') + 2;
          final line = '\n'.allMatches(source.substring(0, start)).length;
          final column = start - (source.lastIndexOf('\n', start - 1) + 1);
          return decl(
            startLine: line,
            startColumn: column,
            endLine: line,
            endColumn: column + name.length,
            isEnumValue: true,
          );
        }

        final result = applyRemoval(source, [
          valueNamed('north'),
          valueNamed('south'),
          valueNamed('east'),
        ]);
        check(result)
          ..doesNotContain('north')
          ..doesNotContain('south')
          ..doesNotContain('east')
          ..doesNotContain(',')
          ..trimmed.equals('enum Direction {\n}');
        expectBalanced(result);
      });

      test('compact single-line enum collapses to an empty body', () {
        const source = 'enum Empty { a, b, c }\n';
        UnusedDeclaration valueNamed(String name) {
          final start = source.indexOf(' $name') + 1;
          return decl(
            startLine: 0,
            startColumn: start,
            endLine: 0,
            endColumn: start + name.length,
            isEnumValue: true,
          );
        }

        final result = applyRemoval(source, [
          valueNamed('a'),
          valueNamed('b'),
          valueNamed('c'),
        ]);
        check(result)
          ..doesNotContain(',')
          ..doesNotContain(',,')
          // Clean span math: header and braces survive, body is emptied.
          ..trimmed.equals('enum Empty {  }');
        expectBalanced(result);
      });
    });

    group('enhanced enum (values, then `;` and other members)', () {
      // Removing the last *value* must drop the value and its separator comma
      // but leave the `;` that terminates the value list and every trailing
      // member (constructors/fields/methods) untouched.

      test('multi-line: removing the last value keeps the `;` and members', () {
        const source = '''
enum E {
  a,
  b;

  const E();
  int get v => 0;
}
''';
        // `b` is the last value, on line index 2, columns 2..3.
        final result = applyRemoval(source, [
          decl(
            startLine: 2,
            startColumn: 2,
            endLine: 2,
            endColumn: 3,
            isEnumValue: true,
          ),
        ]);
        check(result)
          ..doesNotContain('  b')
          // The surviving last value now carries the list-terminating `;`.
          ..contains('  a;')
          ..contains('const E();')
          ..contains('int get v => 0;')
          ..doesNotContain(',,')
          ..doesNotContain(', ;');
        expectBalanced(result);
      });

      test('compact: removing the last value keeps the `;` and members', () {
        const source = 'enum E { a, b; final int x = 0; }\n';
        final start = source.indexOf(' b') + 1;
        final result = applyRemoval(source, [
          decl(
            startLine: 0,
            startColumn: start,
            endLine: 0,
            endColumn: start + 1,
            isEnumValue: true,
          ),
        ]);
        check(result)
          ..trimmed.equals('enum E { a; final int x = 0; }')
          ..doesNotContain(',,');
        expectBalanced(result);
      });

      test('multi-line: removing a middle value keeps the `;` and members', () {
        const source = '''
enum E {
  a,
  b,
  c;

  int get v => 0;
}
''';
        // `b` is a middle value, on line index 2, columns 2..3.
        final result = applyRemoval(source, [
          decl(
            startLine: 2,
            startColumn: 2,
            endLine: 2,
            endColumn: 3,
            isEnumValue: true,
          ),
        ]);
        check(result)
          ..doesNotContain('  b')
          ..contains('  a,')
          // `c` remains the last value and keeps terminating the list with `;`.
          ..contains('  c;')
          ..contains('int get v => 0;')
          ..doesNotContain(',,');
        expectBalanced(result);
      });
    });
  });
}

extension on Subject<String> {
  Subject<String> get trimmed => has('trimmed', (s) => s.trim());
}
