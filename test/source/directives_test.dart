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

  test(
    '`isDirectiveOnly` is true for comments and `library`, `import` and `part of` directives',
    () {
      const expected = {
        '': true,
        ' \n\t\r\n': true,
        '''
// a
/* b /* nested */ c */
/// d''':
            true,
        '''
// Copyright.
library;

import 'dart:async' show Future;
import r'raw.dart' as raw;
import "a.dart" if (dart.library.io) "b.dart";
''':
            true,
        'library my.lib;': true,
        "part of 'owner.dart';": true,
        'part of my.lib;': true,
        "library;import 'a.dart';": true,
        "import 'a.dart' // why\n  show A;": true,
        "import 'a;b.dart';": true,
        'void f() {}': false,
        "import 'a.dart';\nconst x = 1;": false,
        "export 'a.dart';": false,
        "part 'a_part.dart';": false,
        'libraryX;': false,
        "import 'a.dart'": false,
        'import;': false,
        'import': false,
      };
      check({
        for (final source in expected.keys)
          source: isDirectiveOnly(.of(source)),
      }).deepEquals(expected);
    },
  );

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
      "@A<int>.named() import 'a.dart';": ['a.dart'],
      "@ p . A /* c */ <int> . named(1) import 'a.dart';": ['a.dart'],
      "@A({'x': 1}) import 'a.dart'; void f({int? b}) {}": ['a.dart'],
      "@A<({int b})>() import 'a.dart'; class B {}": ['a.dart'],
      r"@A('${{1}}') import 'a.dart'; enum B { c }": ['a.dart'],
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

  group('`libraryOf` and `filesOfLibrary`', () {
    /// Writes [files], by name, into a new directory and returns their paths.
    Map<String, String> write(Map<String, String> files) {
      final dir = createTempDir();
      files.forEach(dir.write);
      return {for (final name in files.keys) name: p.join(dir.path, name)};
    }

    test('a part of a part belongs to the library at the top', () {
      final paths = write({
        'lib.dart': "part 'a.dart';",
        'a.dart': "part of 'lib.dart';\npart 'b.dart';",
        'b.dart': "part of 'a.dart';",
      });
      final library = paths['lib.dart']!;
      final packages = PackageResolver();

      check({
        for (final path in paths.values) path: libraryOf(path, packages),
      }).deepEquals({for (final path in paths.values) path: library});
      check(filesOfLibrary(library, packages)).deepEquals({...paths.values});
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
      final path = write({
        'generator.dart': """
const header = '''
part of 'lib.dart';
''';
""",
      }).values.single;

      check(libraryOf(path, .new())).equals(path);
    });

    test('a part that names its library by name has no known library', () {
      final path = write({'a.dart': 'part of my.lib;'}).values.single;

      check(libraryOf(path, .new())).isNull;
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
