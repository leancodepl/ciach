import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// `--remove` dropping the directives that name a deleted file from lines that
/// hold several directives.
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
      "export 'a.dart'; export 'x.dart';\nvoid f() {}\n":
          "export 'a.dart';\nvoid f() {}\n",
      "export 'x.dart'; export 'a.dart';\nvoid f() {}\n":
          "export 'a.dart';\nvoid f() {}\n",
      "export 'a.dart'; export 'x.dart'; export 'b.dart';\n":
          "export 'a.dart'; export 'b.dart';\n",
      "export 'x.dart'; export 'y.dart';\nvoid f() {}\n": 'void f() {}\n',
      "import 'x.dart'; void f() {}\n": 'void f() {}\n',
      "export 'a.dart'; export 'x.dart'; // Why.\n":
          "export 'a.dart'; // Why.\n",
    };

    expect({
      for (final content in expected.keys) content: withoutEmptyFiles(content),
    }, expected);
  });
}
