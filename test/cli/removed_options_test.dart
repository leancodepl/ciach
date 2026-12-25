/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/cli/removed_options.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('removedOptionMessage names what replaced a removed flag', () {
    check(
      removedOptionMessage(['lib', '--no-fail-public']),
    ).isNotNull().startsWith('`--no-fail-public` was removed: ');
    check(
      removedOptionMessage(['--report-tojson']),
    ).equals('`--report-tojson` was removed: use `--also tojson`.');
    check(removedOptionMessage(['--no-overrides'])).equals(
      '`--no-overrides` was removed: that is the default now, so drop it.',
    );
    check(
      removedOptionMessage(['--operators']),
    ).equals('`--operators` was removed: that is the default now, so drop it.');
    check(removedOptionMessage(['--no-operators'])).equals(
      '`--no-operators` was removed: operators are reported by default now; to keep one, mark it with `// ciach:ignore`.',
    );
    check(removedOptionMessage(['--also', 'operators'])).equals(
      '`--also operators` was removed: operators are reported by default now, so drop it.',
    );
    check(removedOptionMessage(['--also=overrides,operators'])).equals(
      '`--also operators` was removed: operators are reported by default now, so drop it.',
    );
    check(removedOptionMessage(['--also', 'overrides, operators'])).equals(
      '`--also operators` was removed: operators are reported by default now, so drop it.',
    );
    check(
      removedOptionMessage(['--exported']),
    ).equals('`--exported` was removed: that is the default now, so drop it.');
    check(
      removedOptionMessage(['--no-exported']),
    ).equals("`--no-exported` was removed: use `--exported-packages '**'`.");
    check(removedOptionMessage(['--generated-suffix', '.gc.dart'])).equals(
      "`--generated-suffix` was removed: use `--generated-glob '**/*.gc.dart'`.",
    );
    check(removedOptionMessage(['--generated-suffix=.gc.dart'])).equals(
      "`--generated-suffix` was removed: use `--generated-glob '**/*.gc.dart'`.",
    );
    check(removedOptionMessage(['--fail-public'])).equals(
      '`--fail-public` was removed: that is the default now, so drop it.',
    );
    check(removedOptionMessage(['--', '--overrides'])).isNull;
    check(removedOptionMessage(['--also', 'overrides'])).isNull;
  });
}
