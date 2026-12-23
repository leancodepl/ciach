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

  test('the annotations of an import stay', () {
    const code = '''
@TestOn('vm')
import 'x.dart';
import 'a.dart';

int i = 0;
''';

    expect(withoutEmptyFiles(code), '''
@TestOn('vm')
import 'a.dart';

int i = 0;
''');
  });

  test(
    'a file stays when the annotations of its export have type arguments',
    () {
      const code = '''
export 'a.dart';
@Meta<int>()
export 'x.dart';
''';

      expect(withoutEmptyFiles(code), code);
      expect(File(p.join(root.path, 'x.dart')).existsSync(), isTrue);
    },
  );
}
