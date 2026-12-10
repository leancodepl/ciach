/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// Calls the declarations in scenarios/test_only.dart and
// scenarios/test_only_local_annotation.dart that tests use.

import 'package:sample_pkg/scenarios/test_only.dart';
import 'package:sample_pkg/scenarios/test_only_local_annotation.dart';

void main() {
  calledFromAppAndTests();
  calledOnlyFromTests();
  mentionedInDocsAndTests();
  calledFromTestsAndDeadCode();
  markedVisibleForTesting();
  OnlyTestsConstruct().member();
  MarkedClass().member();
  Mixed()
    ..onlyTestsCall()
    ..marked();
  print(Channel.tests);
  print(ConstructedInTests.named());
  print(1.doubledInTests);
  startsChain();
  markedWithHelper();
  cycleStart();
  markedByLocalAnnotation();
}
