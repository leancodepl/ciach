/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// Declarations that only tests use. `test_only_uses.dart` holds the uses
// outside the tests.
//
// Expected test-only findings:
// - `calledOnlyFromTests`
// - `calledFromIntegrationTest`
// - `calledFromPatrolTest`
// - `mentionedInDocsAndTests`
// - `OnlyTestsConstruct`, once, without its members
// - `Mixed.onlyTestsCall`
// - `Channel.tests`
// - `ConstructedInTests.named`
// - `TestOnlyGetter.doubledInTests`
// - `startsChain`
//
// Also expected as test-only, unless `--no-transitive` is given:
// - `calledFromTestsAndDeadCode`
// - `_continuesChain`, `endsChain`, `cycleStart` and `cycleEnd`, which only
//   test-only code uses
//
// Expected unused:
// - `markedButUnused`
// - `deadCaller`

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

ConstructedInTests? accept(ConstructedInTests? value) => value;

// The extension is used through its member, which only tests call.
extension TestOnlyGetter on int {
  int get doubledInTests => this * 2;
}

// A test calls `startsChain`, and only the chain calls the rest of it.
void startsChain() {
  _continuesChain();
  sharedWithApp();
}

void _continuesChain() => endsChain();

void endsChain() {}

// The app calls it too.
void sharedWithApp() {}

// What a declaration that `@visibleForTesting` marks uses is not test-only.
@visibleForTesting
void markedWithHelper() => helperOfMarked();

void helperOfMarked() {}

// A test calls `cycleStart`, and the two call each other.
void cycleStart() => cycleEnd();

void cycleEnd() => cycleStart();
