/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// `--remove` leaving the text of strings alone when it deletes a file.
void main() {
  test('keeps an import of a deleted file that is the text of a string', () {
    final dir = Directory.systemTemp.createTempSync('ciach_strings_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    const source = """
import 'dead.dart';

const template = '''
import 'dead.dart';
''';
""";
    final dead = File(p.join(dir.path, 'dead.dart'))..writeAsStringSync('');
    final generator = File(p.join(dir.path, 'generator.dart'))
      ..writeAsStringSync(source);

    removeDeclarations(const [], dir.path, emptyFiles: ['dead.dart']);

    expect(dead.existsSync(), isFalse);
    expect(generator.readAsStringSync(), """

const template = '''
import 'dead.dart';
''';
""");
  });
}
