/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

void main() {
  // Nothing exists at this path, so its content reads as empty.
  final path = p.join(p.rootPrefix(p.current), 'ciach_missing', 'a.dart');

  test('`cacheLines` replaces the content and line starts read before', () {
    final sources = SourceIndex();
    check(sources.content(path)).equals('');
    check(sources.lineStarts(path)).deepEquals([0]);

    sources.cacheLines(path, ['ab', 'c']);

    check(sources.content(path)).equals('ab\nc');
    check(sources.lineStarts(path)).deepEquals([0, 3]);
  });

  test(
    '`offsetOf` is the offset of a position up to the end of the content, and `null` outside it',
    () {
      final sources = SourceIndex()..cacheLines(path, ['ab', 'c']);

      const expected = {
        (0, 0): 0,
        (1, 1): 4,
        (1, 2): null,
        (2, 0): null,
        (0, -1): null,
        (-1, 0): null,
      };
      check({
        for (final (line, character) in expected.keys)
          (line, character): sources.offsetOf(
            path,
            .new(line: line, character: character),
          ),
      }).deepEquals(expected);
    },
  );
}
