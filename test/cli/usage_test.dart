/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/cli/usage.dart';
import 'package:test/test.dart';

void main() {
  test(
    'the footer wraps the `--kinds` names into indented lines of at most 76 characters',
    () {
      expect(
        usageFooter,
        startsWith('''
Declaration kinds (-k, --kinds):
  class, constant, constructor, enum, enum-value, extension, extension-type,
  field, function, getter, interface, method, mixin, parameter, property,
  setter, typedef, variable

'''),
      );
    },
  );
}
