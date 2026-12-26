---
paths:
  - "test/**"
  - "tool/ciach_lints/test/**"
  - "example/**"
---

# Tests

- Tests use `package:checks`, and import `package:test/scaffolding.dart`, which
  leaves out `expect`. An expectation that `checks` lacks goes in
  `test/support/checks.dart`.
- Check one object with one `check`: write
  `check(result)..exitCode.equals(0)..stdout.contains('A')`, not a `check` for
  each property. A property without a getter gets `has('path', (c) => c.path)`,
  or a getter once it is checked often: in `test/support/checks.dart` when
  several files check it, and otherwise at the end of the test file.
- Check values of different objects, such as `'$out'` and `'$err'`, with a
  `check` each. Don't put them in a record or a list: its failure doesn't name
  the value that is wrong.
- Compare collections with `deepEquals`: `equals` compares them with `==`. Pass
  a `RegExp` to `matchesPattern`, which matches a string literally.
- A test name states the scenario and the result in full words, with code in
  backticks.
- Cover the boundaries and every equivalent form: the first, last and only
  element, all of them, mixed dead and live parts, an enhanced enum, generic
  classes, methods and extensions, positional and named parameters, each
  syntax that can name a declaration (`is`, `is!`, `.new()`, `.named()`,
  `Class.new`), and the neighboring kinds that must not change.
- When the code handles one place where a form can appear, test the others
  too: `super.x` in a constructor in the class body and in a primary
  constructor. A rule that matches by name gets a test with an unrelated
  declaration of the same name. Compile each negative case to check that it
  really differs.
- Call the code under test once per test. When you compare a collection whose
  elements have several fields, make each element a record, not a string that
  encodes the fields.
- To check a function on several inputs, write a map literal from each input
  to its expected result, and compare it with a map that the function builds
  from the same keys. A failure then names the input, as in
  `at ['(1, 1)'] is <5> which does not equal <4>`. A list of results names
  only an index, and a loop of `check`s stops at the first failure.
- In the tests of `tool/ciach_lints`, mark the code that a rule flags in the
  snippet itself, with the markers of the analyzer's `TestCode`: `[!…!]` for a
  single range, and `/*[0*/…/*0]*/` for the first of several. Don't repeat the
  flagged code in a second argument, and don't search the snippet for it.
  Before you make up a format for the input of a test, look for the one that
  the analyzer or `leancode_lint` uses in its own tests.
- One test pins what each default does to a run; other tests and group names
  don't restate it. Don't add a test that only reads back a default or a
  constant, such as `check(options.reportToJson).isFalse` or the full list
  of `--kinds` names: it restates the declaration.
- Put each case under the test that names it.
- Keep a mechanism's fixtures together under `example/lib/scenarios/`, named
  after the mechanism, so that `example/` covers every kind that ciach
  reports. Name each fixture file and its classes after the case that they
  cover, such as `operators_unscanned_override.dart`, not after a made-up
  example such as `operators_ring.dart` with a class `Ring`. When a change
  forces an edit to an unrelated fixture, add a comment there that says why.
- Test your own code, not the behavior of a library that it calls.
- Test a function by calling it and checking its result, in the test file
  named after its library: `promotion_test.dart` calls `isPromotable`, not the
  fix that uses it. Leave its callers' tests to what the callers add.
- Before refactoring code that prints output, pin the output with a test.
- Don't pin output that you know is invalid Dart without saying so in the
  pull request.
- Check hashing and bit operations against a published value.
- A check that you run to answer a reviewer becomes a committed test.
