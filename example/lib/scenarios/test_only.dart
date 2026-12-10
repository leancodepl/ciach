/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// Declarations that only tests use. Expected test-only findings:
// `calledOnlyFromTests`, `calledFromIntegrationTest`, `calledFromPatrolTest`,
// `mentionedInDocsAndTests`, `OnlyTestsConstruct` (once, without its
// members), `Mixed.onlyTestsCall`, `Channel.tests`,
// `ConstructedInTests.named` and `TestOnlyGetter.doubledInTests`, and unless
// `--no-transitive` is given, `calledFromTestsAndDeadCode`. Expected unused:
// `markedButUnused` and `deadCaller`. The `_uses.dart` file holds the uses
// outside the tests.

import 'package:meta/meta.dart';

/// Unlike [mentionedInDocsAndTests], the app calls it too.
void calledFromAppAndTests() {}

void calledOnlyFromTests() {}

void calledFromIntegrationTest() {}

void calledFromPatrolTest() {}

void mentionedInDocsAndTests() {}

void calledFromTestsAndDeadCode() {}

void deadCaller() => calledFromTestsAndDeadCode();

@visibleForTesting
void markedVisibleForTesting() {}

@visibleForTesting
void markedButUnused() {}

class OnlyTestsConstruct {
  void member() {}
}

// Its members are marked too.
@visibleForTesting
class MarkedClass {
  void member() {}
}

class Mixed {
  void calledFromApp() {}

  void onlyTestsCall() {}

  @visibleForTesting
  void marked() {}
}

enum Channel { app, tests }

// The app names the class only as a type.
class ConstructedInTests {
  ConstructedInTests.named();
}

void accept(ConstructedInTests? value) {}

// The extension is used through its member, which only tests call.
extension TestOnlyGetter on int {
  int get doubledInTests => this * 2;
}
