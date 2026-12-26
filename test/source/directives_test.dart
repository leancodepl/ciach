import 'dart:io';

import 'package:ciach/src/source/directives.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  List<String> urisIn(String content) => [
    for (final directive in Directive.allIn(content)) ...directive.uris,
  ];

  group('isDirectiveOnly', () {
    test('holds for nothing, whitespace and comments', () {
      expect(isDirectiveOnly(''), isTrue);
      expect(isDirectiveOnly(' \n\t\r\n'), isTrue);
      expect(
        isDirectiveOnly('''
// a
/* b /* nested */ c */
/// d'''),
        isTrue,
      );
    });

    test('holds for library, import and part-of directives', () {
      expect(
        isDirectiveOnly('''
// Copyright.
library;

import 'dart:async' show Future;
import r'raw.dart' as raw;
import "a.dart" if (dart.library.io) "b.dart";
'''),
        isTrue,
      );
      expect(isDirectiveOnly('library my.lib;'), isTrue);
      expect(isDirectiveOnly("part of 'owner.dart';"), isTrue);
      expect(isDirectiveOnly('part of my.lib;'), isTrue);
      expect(isDirectiveOnly("library;import 'a.dart';"), isTrue);
    });

    test(
      'reads past comments and semicolons in strings inside a directive',
      () {
        expect(isDirectiveOnly("import 'a.dart' // why\n  show A;"), isTrue);
        expect(isDirectiveOnly("import 'a;b.dart';"), isTrue);
      },
    );

    test('fails on anything else', () {
      expect(isDirectiveOnly('void f() {}'), isFalse);
      expect(isDirectiveOnly("import 'a.dart';\nconst x = 1;"), isFalse);
      expect(isDirectiveOnly("export 'a.dart';"), isFalse);
      expect(isDirectiveOnly("part 'a_part.dart';"), isFalse);
      expect(isDirectiveOnly('libraryX;'), isFalse);
      expect(isDirectiveOnly("import 'a.dart'"), isFalse);
      expect(isDirectiveOnly('import;'), isFalse);
      expect(isDirectiveOnly('import'), isFalse);
    });
  });

  test(
    '`Directive.importsIn` returns the imports that are not commented out',
    () {
      expect(
        Directive.importsIn('''
import 'a.dart';
// import 'b.dart';
export 'c.dart';
part 'd.dart';
import "e.dart" as e;
''').map((import) => import.uris.single),
        ['a.dart', 'e.dart'],
      );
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

    expect({
      for (final content in expected.keys) content: urisIn(content),
    }, expected);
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

    expect({
      for (final content in expected.keys) content: urisIn(content),
    }, expected);
  });

  group('libraryOf and filesOfLibrary', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('ciach_parts_'));
    tearDown(() => dir.deleteSync(recursive: true));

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

      expect(
        {for (final path in paths.values) path: libraryOf(path, packages)},
        {for (final path in paths.values) path: paths['lib.dart']},
      );
      expect(filesOfLibrary(paths['lib.dart']!, packages), {...paths.values});
    });

    test(
      'a part belongs to its library when an import precedes it on the line',
      () {
        final paths = write({
          'lib.dart': "import 'dart:io'; part 'a.dart';",
          'a.dart': "part of 'lib.dart';",
        });

        expect(filesOfLibrary(paths['lib.dart']!, .new()), {...paths.values});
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

      expect(libraryOf(path, .new()), path);
    });

    test('a part that names its library by name has no known library', () {
      final paths = write({'a.dart': 'part of my.lib;'});

      expect(libraryOf(paths['a.dart']!, .new()), isNull);
    });

    test('`part of` directives that form a cycle have no library', () {
      final paths = write({
        'a.dart': "part of 'b.dart';",
        'b.dart': "part of 'a.dart';",
      });

      expect(libraryOf(paths['a.dart']!, .new()), isNull);
    });
  });
}
