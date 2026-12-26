/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/source/declared_values.dart';
import 'package:test/scaffolding.dart';

import '../support/parsed_file.dart';

void main() {
  test('`valueNameAfter` skips `new` between the `=` and the class name', () {
    const expected = {
      'const story = new Story();': 'Story',
      'const story =new Story();': 'Story',
    };
    String? valueNameIn(String source) {
      final file = ParsedFile(source);
      file.sources.cacheSemanticTokens(file.path, [
        file.token('const', 'keyword'),
        file.token('story', 'variable'),
        file.token('new', 'keyword'),
        file.token('Story', 'class'),
      ]);
      return valueNameAfter(
        file.sources,
        file.path,
        file.positionOf('story'),
      )?.text;
    }

    check({
      for (final source in expected.keys) source: valueNameIn(source),
    }).deepEquals(expected);
  });

  test('`callArgumentAfter` reads the string right after the `(`', () {
    final file = ParsedFile("const story = Story('held');");
    check(
      callArgumentAfter(file.sources, file.path, file.token('Story', 'class')),
    ).equals('held');
  });
}
