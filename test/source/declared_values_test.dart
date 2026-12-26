/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/declared_values.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  // Nothing exists at this path; each test caches its one line of content.
  final path = p.join(p.rootPrefix(p.current), 'ciach_missing', 'a.dart');

  /// The tokens of [line]: for each pair of [types], its text, searched for
  /// after the previous token, and its token type.
  Iterable<SemanticToken> tokensOf(
    String line,
    List<(String, String)> types,
  ) sync* {
    var from = 0;
    for (final (text, type) in types) {
      final character = line.indexOf(text, from);
      yield SemanticToken(
        line: 0,
        character: character,
        length: text.length,
        type: type,
        modifiers: const {},
        text: text,
      );
      from = character + text.length;
    }
  }

  test('`valueNameAfter` skips `new` between the `=` and the class name', () {
    const expected = {
      'const story = new Story();': 'Story',
      'const story =new Story();': 'Story',
    };
    expect({
      for (final line in expected.keys)
        line: valueNameAfter(
          SourceIndex()
            ..cacheLines(path, [line])
            ..cacheSemanticTokens(
              path,
              tokensOf(line, [
                ('const', 'keyword'),
                ('story', 'variable'),
                ('new', 'keyword'),
                ('Story', 'class'),
              ]).toList(),
            ),
          path,
          const .new(line: 0, character: 6),
        )?.text,
    }, expected);
  });

  test('`callArgumentAfter` reads the string right after the `(`', () {
    const line = "const story = Story('held');";
    final sources = SourceIndex()..cacheLines(path, [line]);
    final tokens = tokensOf(line, [
      ('const', 'keyword'),
      ('story', 'variable'),
      ('Story', 'class'),
      ("'held'", 'string'),
    ]).toList();

    expect(callArgumentAfter(sources, path, tokens[2]), 'held');
  });
}
