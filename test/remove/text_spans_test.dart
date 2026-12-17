/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/remove/text_spans.dart';
import 'package:test/test.dart';

void main() {
  test('`mergeSpans` merges overlapping and adjacent spans, in order', () {
    expect(
      mergeSpans([
        (start: 10, end: 12),
        (start: 0, end: 4),
        (start: 4, end: 6),
        (start: 5, end: 8),
      ]),
      [(start: 0, end: 8), (start: 10, end: 12)],
    );
  });

  test(
    '`skipSameLineBlank` stops at a line break and at the end of the content',
    () {
      expect(
        [skipSameLineBlank('a, \nb', 2), skipSameLineBlank('a,  ', 2)],
        [3, 4],
      );
    },
  );
}
