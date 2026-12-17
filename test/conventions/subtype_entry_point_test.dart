/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/conventions/entry_points.dart';
import 'package:test/test.dart';

void main() {
  final rule = SubtypeEntryPoint('Endpoint', reason: 'called by Serverpod');

  test('says that the supertype keeps the class and its public methods', () {
    expect(
      rule.reason,
      'has `Endpoint` among its supertypes, so its public methods are entry points',
    );
  });

  test('says that a class is kept for the entry point that it declares', () {
    expect(
      rule.containerReason('Greeting.hello'),
      'declares the entry point Greeting.hello',
    );
  });
}
