/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/cli/option_values.dart';
import 'package:ciach/src/cli/usage.dart';
import 'package:test/scaffolding.dart';

void main() {
  test(
    'the footer wraps the `--kinds` names into indented lines of at most 76 characters',
    () {
      final [heading, ...rest] = usageFooter.split('\n');
      final kindLines = rest.takeWhile((line) => line.isNotEmpty).toList();

      check(heading).equals('Declaration kinds (-k, --kinds):');
      check(kindLines)
        ..every(
          .it()
            ..startsWith('  ')
            ..length.isLessOrEqual(76),
        )
        ..has(
          'kinds',
          (lines) => lines.map((line) => line.trim()).join(' '),
        ).equals(kindNames);
    },
  );
}
