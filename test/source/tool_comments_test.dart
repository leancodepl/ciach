/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/source/tool_comments.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('isNextLineDirective', () {
    test('matches `ignore:` in any case', () {
      check(isNextLineDirective('// IGNORE: avoid_print')).isTrue;
      check(isNextLineDirective('// a note')).isFalse;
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

      check({
        for (final (start, end) in accepted.keys)
          (start, end): isAccepted(start, end),
      }).deepEquals(accepted);
    });
  });
}
