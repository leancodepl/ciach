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

    expect(
      [
        for (final offset in [0, 2, 3, 4]) positionIn(starts, offset),
      ],
      const [
        Position(line: 0, character: 0),
        Position(line: 0, character: 2),
        Position(line: 1, character: 0),
        Position(line: 1, character: 1),
      ],
    );
  });
}
