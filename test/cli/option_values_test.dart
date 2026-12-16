/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/cli/option_values.dart';
import 'package:test/test.dart';

void main() {
  test('`kindNames` lists every `--kinds` name in alphabetical order', () {
    expect(
      kindNames,
      'class, constant, constructor, enum, enum-value, extension, '
      'extension-type, field, function, getter, interface, method, mixin, '
      'parameter, property, setter, typedef, variable',
    );
  });
}
