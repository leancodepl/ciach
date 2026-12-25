import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/source/directives.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/temp_dir.dart';

void main() {
  List<String> urisIn(String content) => [
    for (final directive in Directive.allIn(content)) ...directive.uris,
  ];

  group('isDirectiveOnly', () {
    test('holds for nothing, whitespace and comments', () {
      check(isDirectiveOnly('')).isTrue;
      check(isDirectiveOnly(' \n\t\r\n')).isTrue;
      check(
        isDirectiveOnly('''
// a
/* b /* nested */ c */
/// d'''),
      ).isTrue;
    });

    test('holds for library, import and part-of directives', () {
      check(
        isDirectiveOnly('''
// Copyright.
library;

import 'dart:async' show Future;
import r'raw.dart' as raw;
import "a.dart" if (dart.library.io) "b.dart";
'''),
      ).isTrue;
      check(isDirectiveOnly('library my.lib;')).isTrue;
      check(isDirectiveOnly("part of 'owner.dart';")).isTrue;
      check(isDirectiveOnly('part of my.lib;')).isTrue;
      check(isDirectiveOnly("library;import 'a.dart';")).isTrue;
    });

    test(
      'reads past comments and semicolons in strings inside a directive',
      () {
        check(isDirectiveOnly("import 'a.dart' // why\n  show A;")).isTrue;
        check(isDirectiveOnly("import 'a;b.dart';")).isTrue;
      },
    );

    test('fails on anything else', () {
      check(isDirectiveOnly('void f() {}')).isFalse;
      check(isDirectiveOnly("import 'a.dart';\nconst x = 1;")).isFalse;
      check(isDirectiveOnly("export 'a.dart';")).isFalse;
      check(isDirectiveOnly("part 'a_part.dart';")).isFalse;
      check(isDirectiveOnly('libraryX;')).isFalse;
      check(isDirectiveOnly("import 'a.dart'")).isFalse;
      check(isDirectiveOnly('import;')).isFalse;
      check(isDirectiveOnly('import')).isFalse;
    });
  });

  test(
    '`Directive.importsIn` returns the imports that are not commented out',
    () {
      check(
        Directive.importsIn('''
import 'a.dart';
// import 'b.dart';
export 'c.dart';
part 'd.dart';
import "e.dart" as e;
''').map((import) => import.uris.single),
      ).deepEquals(['a.dart', 'e.dart']);
    },
  );

  test('`Directive.allIn` finds every directive on a line', () {
    const expected = {
      "export 'a.dart'; export 'b.dart';": ['a.dart', 'b.dart'],
      "export 'a.dart';export 'b.dart';": ['a.dart', 'b.dart'],
      "import 'a.dart'; export 'b.dart'; part 'c.dart';": [
        'a.dart',
        'b.dart',
        'c.dart',
      ],
      "library; export 'a.dart';": ['a.dart'],
      "export 'a.dart'\n    show A; export 'b.dart';": ['a.dart', 'b.dart'],
      "@Deprecated('Use b.') export 'a.dart';": ['a.dart'],
      "@experimental export 'a.dart';": ['a.dart'],
      "export 'a.dart'; // export 'b.dart';": ['a.dart'],
      "#!/usr/bin/env dart\nimport 'a.dart';": ['a.dart'],
      "import /* b */ 'a.dart' /* ; */ show A;": ['a.dart'],
      "import 'package:a/' 'b.dart';": ['package:a/b.dart'],
      "export 'src/' // why\n    r'a.dart' show A;": ['src/a.dart'],
      "import 'a.dart' if (x == 'y') 'b' '.dart';": ['a.dart', 'b.dart'],
    };

    check({
      for (final content in expected.keys) content: urisIn(content),
    }).deepEquals(expected);
  });

  test('`Directive.allIn` leaves out the text of strings', () {
    const expected = {
      """
const a = '''
part of 'x.dart';
''';
""":
          <String>[],
      '''
const a = """
import 'x.dart';
""";
''':
          <String>[],
      """
const a = r'''
export 'x.dart';
''';
""":
          <String>[],
      r"""
const a = '''
${b('''
part 'x.dart';
''')}
''';
""":
          <String>[],
      """
import 'a.dart';
const a = '''
import 'x.dart';
''';
""": [
        'a.dart',
      ],
      """
@A('''
part of x
''')
import 'a.dart';
export 'b.dart';
""": [
        'a.dart',
        'b.dart',
      ],
    };

    check({
      for (final content in expected.keys) content: urisIn(content),
    }).deepEquals(expected);
  });

  group('libraryOf and filesOfLibrary', () {
    late Directory dir;

    setUp(() => dir = createTempDir());

    /// Writes [files], by name, into [dir] and returns their paths.
    Map<String, String> write(Map<String, String> files) => {
      for (final MapEntry(key: name, value: content) in files.entries)
        name: (File(p.join(dir.path, name))..writeAsStringSync(content)).path,
    };

    test('a part of a part belongs to the library at the top', () {
      final paths = write({
        'lib.dart': "part 'a.dart';",
        'a.dart': "part of 'lib.dart';\npart 'b.dart';",
        'b.dart': "part of 'a.dart';",
      });
      final packages = PackageResolver();

      check({
        for (final path in paths.values) path: libraryOf(path, packages),
      }).deepEquals({for (final path in paths.values) path: paths['lib.dart']});
      check(
        filesOfLibrary(paths['lib.dart']!, packages),
      ).deepEquals({...paths.values});
    });

    test(
      'a part belongs to its library when an import precedes it on the line',
      () {
        final paths = write({
          'lib.dart': "import 'dart:io'; part 'a.dart';",
          'a.dart': "part of 'lib.dart';",
        });

        check(
          filesOfLibrary(paths['lib.dart']!, .new()),
        ).deepEquals({...paths.values});
      },
    );

    test('a file with a `part of` directive in a string is a library', () {
      final paths = write({
        'generator.dart': """
const header = '''
part of 'lib.dart';
''';
""",
      });
      final path = paths['generator.dart']!;

      check(libraryOf(path, .new())).equals(path);
    });

    test('a part that names its library by name has no known library', () {
      final paths = write({'a.dart': 'part of my.lib;'});

      check(libraryOf(paths['a.dart']!, .new())).isNull;
    });

    test('`part of` directives that form a cycle have no library', () {
      final paths = write({
        'a.dart': "part of 'b.dart';",
        'b.dart': "part of 'a.dart';",
      });

      check(libraryOf(paths['a.dart']!, .new())).isNull;
    });
  });
}
