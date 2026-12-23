/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/cli/removed_options.dart';
import 'package:test/test.dart';

void main() {
  test('removedOptionMessage names what replaced a removed flag', () {
    expect(
      removedOptionMessage(['lib', '--no-fail-public']),
      startsWith('`--no-fail-public` was removed: '),
    );
    expect(
      removedOptionMessage(['--report-tojson']),
      '`--report-tojson` was removed: use `--also tojson`.',
    );
    expect(
      removedOptionMessage(['--no-overrides']),
      '`--no-overrides` was removed: that is the default now, so drop it.',
    );
    expect(
      removedOptionMessage(['--operators']),
      '`--operators` was removed: that is the default now, so drop it.',
    );
    expect(
      removedOptionMessage(['--no-operators']),
      '`--no-operators` was removed: operators are reported by default now; to keep one, mark it with `// ciach:ignore`.',
    );
    expect(
      removedOptionMessage(['--also', 'operators']),
      '`--also operators` was removed: operators are reported by default now, so drop it.',
    );
    expect(
      removedOptionMessage(['--also=overrides,operators']),
      '`--also operators` was removed: operators are reported by default now, so drop it.',
    );
    expect(
      removedOptionMessage(['--also', 'overrides, operators']),
      '`--also operators` was removed: operators are reported by default now, so drop it.',
    );
    expect(
      removedOptionMessage(['--exported']),
      '`--exported` was removed: that is the default now, so drop it.',
    );
    expect(
      removedOptionMessage(['--no-exported']),
      "`--no-exported` was removed: use `--exported-packages '**'`.",
    );
    expect(
      removedOptionMessage(['--generated-suffix', '.gc.dart']),
      "`--generated-suffix` was removed: use `--generated-glob '**/*.gc.dart'`.",
    );
    expect(
      removedOptionMessage(['--generated-suffix=.gc.dart']),
      "`--generated-suffix` was removed: use `--generated-glob '**/*.gc.dart'`.",
    );
    expect(
      removedOptionMessage(['--fail-public']),
      '`--fail-public` was removed: that is the default now, so drop it.',
    );
    expect(removedOptionMessage(['--', '--overrides']), isNull);
    expect(removedOptionMessage(['--also', 'overrides']), isNull);
  });
}
