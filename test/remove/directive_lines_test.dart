import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../support/package_removal.dart';

/// `--remove` dropping the directives that name a deleted file from lines that
/// hold several directives, and what it leaves in place: their annotations and
/// the text of strings.
void main() {
  /// Returns the files that `--remove` changes when it deletes the empty
  /// `x.dart` and `y.dart` next to a `user.dart` with [content].
  Map<String, String?> changes(String content) => removeGone(
    {'x.dart': '', 'y.dart': '', 'user.dart': content},
    emptyFiles: const ['x.dart', 'y.dart'],
  ).changes;

  /// Returns [content] after `--remove` deleted the empty files `x.dart` and
  /// `y.dart`.
  String? withoutEmptyFiles(String content) => changes(content)['user.dart'];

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
      "import 'x' '.dart'; void f() {}\n": 'void f() {}\n',
      "export 'a.dart'; export 'x.dart'; // Why.\n":
          "export 'a.dart'; // Why.\n",
    };

    check({
      for (final content in expected.keys) content: withoutEmptyFiles(content),
    }).deepEquals(expected);
  });

  test('an import in a string stays when its file is deleted', () {
    const template = """
const template = '''
import 'x.dart';
''';
""";

    check(withoutEmptyFiles("import 'x.dart';\n$template")).equals(template);
  });

  test('an import leaves its annotations to the directive after it', () {
    const expected = {
      '''
@TestOn('vm')
import 'x.dart';
import 'a.dart';
''': '''
@TestOn('vm')
import 'a.dart';
''',
      '''
import 'a.dart';
@GenerateMocks([A])
import 'x.dart';
export 'b.dart';
''': '''
import 'a.dart';
@GenerateMocks([A])
export 'b.dart';
''',
      "@internal import 'x.dart';import 'a.dart';\n":
          "@internal import 'a.dart';\n",
    };

    check({
      for (final content in expected.keys) content: withoutEmptyFiles(content),
    }).deepEquals(expected);
  });

  test('a directive stays when its annotations have nowhere to go', () {
    const annotations = [
      "@TestOn('vm')",
      '@Meta<int>()',
      '@ Meta /* a */ <int> /* b */ . named()',
      '@Meta<List<int> Function(int)>.named()',
      '@Meta(1 < 2, [3], {4: (5)})',
      '''
@Meta(
  1, // )
)''',
      r"@Meta('it\'s )')",
      '@a.b.c',
      '@internal @Since(("1"))',
    ];
    final contents = [
      for (final annotation in annotations) ...[
        "import 'a.dart';\n$annotation import 'x.dart';\n",
        "$annotation import 'x.dart';\nclass A {}\n",
        '''
$annotation
export 'x.dart';
int i = 0;
''',
        '''
$annotation
export 'a.dart';
@A() export 'x.dart';
''',
      ],
    ];
    check({
      for (final content in contents) content: changes(content),
    }).deepEquals({
      for (final content in contents) content: {'y.dart': null},
    });
  });

  test('a file that holds an annotated directive is not empty', () {
    check(
      removeGone(
        const {'mocks.dart': "@GenerateMocks([A])\nimport 'a.dart';\n"},
        emptyFiles: const ['mocks.dart'],
      ).changes,
    ).isEmpty;
  });
}
