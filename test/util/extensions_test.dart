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
    check('Map<String, List<int>>'.withoutTypeArguments).equals('Map');
    check('Story <T>'.withoutTypeArguments).equals('Story');
    check('Story'.withoutTypeArguments).equals('Story');
  });
}
