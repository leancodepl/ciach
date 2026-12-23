import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// `--remove` dropping the directives that name a deleted file from lines that
/// hold several directives, and the annotations of those directives.
void main() {
  late Directory root;

  setUp(() => root = .systemTemp.createTempSync('ciach_directive_lines_'));
  tearDown(() => root.deleteSync(recursive: true));

  /// Returns [content] after `--remove` deleted the empty files `x.dart` and
  /// `y.dart`.
  String withoutEmptyFiles(String content) {
    for (final name in ['x.dart', 'y.dart']) {
      File(p.join(root.path, name)).writeAsStringSync('');
    }
    final file = File(p.join(root.path, 'user.dart'))
      ..writeAsStringSync(content);
    removeDeclarations(
      const [],
      root.path,
      emptyFiles: const ['x.dart', 'y.dart'],
    );
    return file.readAsStringSync();
  }

  test('only the directives that name a deleted file leave their line', () {
    const expected = {
      '''
export 'a.dart'; export 'x.dart';
void f() {}
''': '''
export 'a.dart';
void f() {}
''',
      '''
export 'x.dart'; export 'a.dart';
void f() {}
''': '''
export 'a.dart';
void f() {}
''',
      "export 'a.dart'; export 'x.dart'; export 'b.dart';\n":
          "export 'a.dart'; export 'b.dart';\n",
      '''
export 'x.dart'; export 'y.dart';
void f() {}
''':
          'void f() {}\n',
      "import 'x.dart'; void f() {}\n": 'void f() {}\n',
      "export 'a.dart'; export 'x.dart'; // Why.\n":
          "export 'a.dart'; // Why.\n",
    };

    expect({
      for (final content in expected.keys) content: withoutEmptyFiles(content),
    }, expected);
  });

  test('an export goes with its annotations', () {
    const expected = {
      '''
export 'a.dart';
@Deprecated('Use a.')
export 'x.dart';
''':
          "export 'a.dart';\n",
      '''
@Deprecated('Use (a); not x.')
export 'x.dart';
export 'a.dart';
''':
          "export 'a.dart';\n",
      '''
export 'a.dart';
@internal @Since(('1'))
export 'x.dart';
int i = 0;
''': '''
export 'a.dart';
int i = 0;
''',
      "export 'a.dart'; @internal export 'x.dart';\n": "export 'a.dart';\n",
    };

    expect({
      for (final content in expected.keys) content: withoutEmptyFiles(content),
    }, expected);
  });

  test('an export goes with annotations that hold brackets and strings', () {
    const annotations = [
      '@Meta<int>()',
      '@Meta<List<int> Function(int)>()',
      '@Meta(1 < 2, [3], {4: (5)})',
      '''
@Meta(
  1, // )
)''',
      r"@Meta('it\'s )')",
      "@Meta('''\n)''')",
      '@a.b.c',
    ];

    expect(
      {
        for (final annotation in annotations)
          annotation: withoutEmptyFiles('''
export 'a.dart';
$annotation export 'x.dart';
'''),
      },
      {for (final annotation in annotations) annotation: "export 'a.dart';\n"},
    );
  });

  test('only the first import leaves its annotations, and only to code', () {
    const annotated = '''
@TestOn('vm')
import 'x.dart';
''';
    const expected = {
      '''
${annotated}import 'a.dart';
int i = 0;
''': '''
@TestOn('vm')
import 'a.dart';
int i = 0;
''',
      '${annotated}int i = 0;\n': "@TestOn('vm')\nint i = 0;\n",
      '''
import 'a.dart';
${annotated}int i = 0;
''':
          "import 'a.dart';\nint i = 0;\n",
    };

    expect({
      for (final content in expected.keys) content: withoutEmptyFiles(content),
    }, expected);
  });

  test('a file that held only an annotated import is deleted', () {
    File(p.join(root.path, 'x.dart')).writeAsStringSync('');
    final user = File(p.join(root.path, 'user.dart'))
      ..writeAsStringSync("@TestOn('vm')\nimport 'x.dart';\n");

    removeDeclarations(const [], root.path, emptyFiles: const ['x.dart']);

    expect(user.existsSync(), isFalse);
  });
}
