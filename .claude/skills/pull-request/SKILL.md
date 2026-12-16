---
name: pull-request
description: Prepare, open or update a ciach pull request. Use before you push a branch, open a pull request, write or edit its description, or ask for review, and when the pull request that a branch is stacked on merges.
---

# Pull requests

## Before you ask for review, and after each review round

1. Reread the whole diff against the base branch, not only the latest commit.
   Look for a helper that only one caller needs since a refactor, a filter
   that another one already covers, a doc line left over from an edit, and a
   name that no longer says what its value holds.
2. Reread all the prose that the branch adds, with `.claude/rules/writing.md`
   in mind.
3. Check that a change that users see has its CHANGELOG.md entry, and that
   every text that the change made untrue is fixed: comments, README.md, the
   docs page, `--help` and MIGRATION.md.
4. Do the steps that the rules ask for, such as a provenance header, instead
   of listing them as to-dos.
5. Run `dart run tool/presubmit.dart --pr N`, with `--base` set to the branch
   below when the pull request is stacked.

## Scope

- Keep the pull request to one concern; unrelated features go in their own
  pull requests. A small fix to code that the pull request already touches
  belongs in it; size it before you propose a follow-up.
- After splitting a pull request in two, remove what only the other half
  needed.

## The description

- Say what the pull request does, in proportion to its size, without lists of
  private names, superlatives or guesses about other pull requests.
- Say what you removed and why, and why a special case for one package or
  framework stays.
- When you write something that a package might already provide, say which
  packages you looked at and why they don't fit.
- Write test notes that a reader can check: "Without the `'variable'` line in
  `cross_library_refs.dart`, the new case fails on Dart 3.13.4; all tests
  pass with this pull request."
- End the description with one attribution footer, not two.

## Stacked pull requests

When the pull request that yours is stacked on merges, retarget yours, and
check that CI ran on its new head.
