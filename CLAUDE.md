# ciach

ciach finds and removes unused declarations in Dart and Flutter packages, and
reads the code through the Dart analysis server. `lib/src/finder.dart` wires
the stages of a scan, and its library doc maps the directories of `lib/src/`.

## Where the instructions are

This file holds what applies to every task. The rest loads when it is needed:

- `.claude/rules/writing.md` applies to every sentence that you write, from a
  doc comment to a review reply, and is always loaded.
- The other files in `.claude/rules/` load when you read or edit a file that
  they cover: Dart code, tests, user docs, CLI output, the changelog, the lint
  plugin, the website and the workflows.
- Load the `pull-request` skill before you open or update a pull request, and
  the `review-comments` skill before you act on a review.

The lints in `analysis_options.yaml` and `tool/ciach_lints`, the tests and the
scripts in `tool/` check whatever a program can, and the rules don't repeat
them. When a lint fires, fix the code. Ignore it only when the problem that it
guards against can't happen in ciach (JavaScript number precision can't, on
the Dart VM), with one `// ignore:` that says why. An ignore of a rule from
`tool/ciach_lints` names the plugin too: `// ignore: ciach_lints/<rule>`. A
package turns a rule off only in its own `analysis_options.yaml`, with a
comment that says why.

## Checks

Run `dart run tool/presubmit.dart` before you push. It runs the checks that CI
runs in the root, in `tool/ciach_lints/` and, when the branch changes it, in
`website/`, and the changelog check. Use the
newest patch of the SDK line in the `sdk:` of `.github/workflows/test.yml`;
the script fails on another line. A hook formats each Dart file that you
edit.

## What ciach must never do

- When ciach can't be sure that a declaration is unused, it keeps it. A missed
  finding is acceptable; a removal that breaks the build of the user's code,
  or of a package that uses it, is the worst outcome, and no speedup justifies
  the risk. When a check trusts an answer that may be wrong, such as the
  server's references, make it err toward keeping.
- Never leave the user's code unable to compile, or with a comment that names
  deleted code. When a removal can't be clean, block it and say what the user
  should change. When the complete change is possible, make it in the same
  pull request and list the cases that block it.
- Don't let a default that deletes code rest on a guess such as
  `publish_to: none`; prefer explicit config with the safe default.
- Don't leave a case out as a shortcut, or because of a limit that you haven't
  checked ("can't be told apart"). Check what the exclusion does to the rest
  of the code. Whether to handle a new kind of case is the reviewer's call.

## Scope

- Don't add what nobody asked for: a flag that turns the new behavior off, a
  deprecated alias, a second accepted spelling of an input, a config key that
  only narrows a rule, or a second quick fix that goes the other way. Ask
  first.
- Weigh the value of every addition against its cost, also one that you
  thought of yourself. When it finds nothing in this repository or in
  `example/`, or adds more code than the problem warrants, say so instead of
  building it.
- Keep a pull request to one concern. A small fix to code that it already
  touches belongs in it.
- Every pull request that changes what users see adds a CHANGELOG.md entry
  under `## Unreleased`, without being asked.

## Check before you claim

Check a claim before you write it: how the code behaves, what a library, the
SDK or the analysis server does, what a change costs, what the repository
has, or that something doesn't exist. Run the case, read the code, measure,
or search pub properly, and say so when something is a guess. When asked to
simplify something, try it before saying that it can't be simpler. Describe a
bug by the steps that reproduce it and the wrong output that you saw.

## Git

When the base branch moves, merge it in; never rebase, amend or force-push a
pushed branch, even when asked to update it with `main`. A hunk that lands in
a file that a split emptied belongs in the file that its code moved to. After
the merge, search the base for copies of the helpers that the branch adds, and
reread each prose conflict against both sides, so that no heading or
paragraph is lost.

## Keeping the instructions current

When a correction could have been prevented by a general rule, add the rule,
or sharpen the one that should have caught it, in the same pull request.

- Prefer a check to a rule. Turn on a lint from the Dart linter or
  `leancode_lint`, or write one in `tool/ciach_lints`, a test or a script.
  Then cut the rule down to what the check can't see.
- Write the rule one step more general than the correction, with a short
  example when it makes the rule clearer.
- Put it in the file that covers it: this file only for what every task
  needs, `.claude/rules/` for what applies to some files, a skill for a
  procedure. When a rule already covers the case, sharpen it instead of adding
  a second one.
- Leave out what concerns one line of code.
