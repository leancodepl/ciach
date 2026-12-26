/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/remove/text_spans.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('`mergeSpans` merges overlapping and adjacent spans, in order', () {
    check(
      mergeSpans([
        (start: 10, end: 12),
        (start: 0, end: 4),
        (start: 4, end: 6),
        (start: 5, end: 8),
      ]),
    ).deepEquals([(start: 0, end: 8), (start: 10, end: 12)]);
  });

  test(
    '`skipSameLineBlank` stops at a line break and at the end of the content',
    () {
      const expected = {'a, \nb': 3, 'a,  ': 4};
      check({
        for (final text in expected.keys) text: skipSameLineBlank(text, 2),
      }).deepEquals(expected);
    },
  );
}
