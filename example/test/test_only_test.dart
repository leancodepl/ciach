/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// Calls the declarations in scenarios/test_only.dart that tests use.

import 'package:sample_pkg/scenarios/test_only.dart';

void main() {
  calledFromAppAndTests();
  calledOnlyFromTests();
  mentionedInDocsAndTests();
  calledFromTestsAndDeadCode();
  markedVisibleForTesting();
  OnlyTestsConstruct().member();
  Mixed().onlyTestsCall();
  print(Channel.tests);
  print(ConstructedInTests.named());
  print(1.doubledInTests);
  startsChain();
  cycleStart();
}
