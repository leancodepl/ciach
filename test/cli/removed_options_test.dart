/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/cli/removed_options.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('`removedOptionMessage` says what to do instead of a removed option', () {
    const isTheDefault = 'was removed: that is the default now, so drop it.';
    const alsoOperators =
        '`--also operators` was removed: operators are reported by default now, so drop it.';
    const generatedSuffix =
        "`--generated-suffix` was removed: use `--generated-glob '**/*.gc.dart'`.";
    const expected = {
      [
        'lib',
        '--no-fail-public',
      ]: '`--no-fail-public` was removed: every finding counts toward the exit code; to leave out what other packages can import, list those packages in `exported-packages`.',
      ['--fail-public']: '`--fail-public` $isTheDefault',
      ['--report-tojson']:
          '`--report-tojson` was removed: use `--also tojson`.',
      ['--no-overrides']: '`--no-overrides` $isTheDefault',
      ['--operators']: '`--operators` $isTheDefault',
      [
        '--no-operators',
      ]: '`--no-operators` was removed: operators are reported by default now; to keep one, mark it with `// ciach:ignore`.',
      ['--also', 'operators']: alsoOperators,
      ['--also=overrides,operators']: alsoOperators,
      ['--also', 'overrides, operators']: alsoOperators,
      ['--also', 'overrides']: null,
      ['--exported']: '`--exported` $isTheDefault',
      ['--no-exported']:
          "`--no-exported` was removed: use `--exported-packages '**'`.",
      ['--generated-suffix', '.gc.dart']: generatedSuffix,
      ['--generated-suffix=.gc.dart']: generatedSuffix,
      ['--', '--overrides']: null,
    };

    check({
      for (final arguments in expected.keys)
        arguments: removedOptionMessage(arguments),
    }).deepEquals(expected);
  });
}
