/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/cli/options.dart';
import 'package:test/scaffolding.dart';

void main() {
  ResolvedOptions resolve(List<String> arguments) => resolveOptions(
    resolveConfiguration(arguments, const .empty()),
    progressDefault: false,
    detectedCi: null,
  );

  test('`finderOptions` takes the Dart executable that `--dart` names', () {
    check(
      resolve(const ['--dart', '/sdk/bin/dart']).finderOptions().dartExecutable,
    ).equals('/sdk/bin/dart');
  });

  test(
    '`finderOptions` prefers the Dart executable that its caller passes',
    () {
      check(
        resolve(const [
          '--dart',
          '/sdk/bin/dart',
        ]).finderOptions(dartExecutable: '/other/dart').dartExecutable,
      ).equals('/other/dart');
    },
  );
}
