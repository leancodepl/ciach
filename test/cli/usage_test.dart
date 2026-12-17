/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/cli/option_values.dart';
import 'package:ciach/src/cli/usage.dart';
import 'package:test/test.dart';

void main() {
  test(
    'the footer wraps the `--kinds` names into indented lines of at most 76 characters',
    () {
      final [heading, ...rest] = usageFooter.split('\n');
      final kindLines = rest.takeWhile((line) => line.isNotEmpty).toList();

      expect(heading, 'Declaration kinds (-k, --kinds):');
      expect(
        kindLines,
        everyElement(allOf(startsWith('  '), hasLength(lessThanOrEqualTo(76)))),
      );
      expect(kindLines.map((line) => line.trim()).join(' '), kindNames);
    },
  );
}
