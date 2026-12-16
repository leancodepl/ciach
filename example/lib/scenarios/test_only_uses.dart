/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// The uses outside the tests for scenarios/test_only.dart.

import 'package:sample_pkg/scenarios/test_only.dart';

void main() {
  calledFromAppAndTests();
  Mixed().calledFromApp();
  print(Channel.app);
  accept(null);
  sharedWithApp();
}
