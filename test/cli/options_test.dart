/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/cli/options.dart';
import 'package:test/test.dart';

void main() {
  ResolvedOptions resolve(List<String> arguments) => resolveOptions(
    resolveConfiguration(arguments, const .empty()),
    progressDefault: false,
    detectedCi: null,
  );

  test('`finderOptions` takes the Dart executable that `--dart` names', () {
    expect(
      resolve(const ['--dart', '/sdk/bin/dart']).finderOptions().dartExecutable,
      '/sdk/bin/dart',
    );
  });

  test(
    '`finderOptions` prefers the Dart executable that its caller passes',
    () {
      expect(
        resolve(const [
          '--dart',
          '/sdk/bin/dart',
        ]).finderOptions(dartExecutable: '/other/dart').dartExecutable,
        '/other/dart',
      );
    },
  );
}
