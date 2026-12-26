/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'package:ciach/src/source/tool_comments.dart';
import 'package:test/test.dart';

void main() {
  group('isNextLineDirective', () {
    test('matches `ignore:` in any case', () {
      expect(isNextLineDirective('// IGNORE: avoid_print'), isTrue);
      expect(isNextLineDirective('// a note'), isFalse);
    });
  });

  group('RangeComments', () {
    test('rejects what is not the text of two different comments', () {
      const accepted = {
        ('a', 'b'): true,
        ('#region', '#endregion'): true,
        ('', 'b'): false,
        ('a', '// b'): false,
        (' a', 'b'): false,
        ('a', 'b '): false,
        ('a', 'b\nc'): false,
        ('a', 'a'): false,
      };
      bool isAccepted(String start, String end) {
        try {
          RangeComments(start: start, end: end);
          return true;
        } on FormatException {
          return false;
        }
      }

      expect({
        for (final (start, end) in accepted.keys)
          (start, end): isAccepted(start, end),
      }, accepted);
    });

    test('close at `dart format on` only after `//` and one space', () {
      const closes = {
        '// dart format on': true,
        '//dart format on': false,
        '//  dart format on': false,
      };
      final formatter = RangeComments.builtIn.singleWhere(
        (pair) => pair.end == 'dart format on',
      );
      expect({
        for (final comment in closes.keys)
          comment: formatter.isClosing(comment),
      }, closes);
    });
  });
}
