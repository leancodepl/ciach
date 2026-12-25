/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('`withoutTypeArguments` drops the type arguments of a type name', () {
    const expected = {
      'Map<String, List<int>>': 'Map',
      'Story <T>': 'Story',
      'Story': 'Story',
    };
    check({
      for (final type in expected.keys) type: type.withoutTypeArguments,
    }).deepEquals(expected);
  });
}
