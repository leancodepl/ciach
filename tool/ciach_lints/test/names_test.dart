/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach_lints/src/names.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('`withoutLeadingUnderscores` drops the leading underscores, and returns `null` when nothing else is left', () {
    const expected = {
      '_items': 'items',
      '__items': 'items',
      'items': 'items',
      '_all_items_': 'all_items_',
      '_': null,
      '__': null,
    };
    check({
      for (final name in expected.keys) name: withoutLeadingUnderscores(name),
    }).deepEquals(expected);
  });
}
