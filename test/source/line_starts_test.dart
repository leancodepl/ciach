/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/source/line_starts.dart';
import 'package:pro_lsp/pro_lsp.dart' show Position;
import 'package:test/test.dart';

void main() {
  test('`positionIn` puts the offset of a line start on that line', () {
    // The content `ab\nc`.
    const starts = [0, 3];

    const expected = {
      0: Position(line: 0, character: 0),
      2: Position(line: 0, character: 2),
      3: Position(line: 1, character: 0),
      4: Position(line: 1, character: 1),
    };
    expect({
      for (final offset in expected.keys) offset: positionIn(starts, offset),
    }, expected);
  });
}
