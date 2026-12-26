/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/conventions/serialization.dart';
import 'package:test/scaffolding.dart';

void main() {
  test(
    '`isJsonValueType` accepts JSON value types, nullable or parameterized',
    () {
      const expected = {
        'Map<String, dynamic>': true,
        'List<int>?': true,
        'String': true,
        'num': true,
        'Object?': true,
        'dynamic': true,
        'Map<String, Object?> ': true,
        'Widget': false,
        'MapEntry<int, int>': false,
        'Strings': false,
        '': false,
        // An omitted type.
        null: false,
      };

      check({
        for (final type in expected.keys) type: isJsonValueType(type),
      }).deepEquals(expected);
    },
  );
}
