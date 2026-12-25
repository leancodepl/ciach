---
paths:
  - "CHANGELOG.md"
---

# CHANGELOG.md

`tool/check_changelog.dart`, which CI and `tool/presubmit.dart` run, checks
that every new entry has at most 40 words and ends with a link to its
pull request, never to an issue:
`([#N](https://github.com/leancodepl/ciach/pull/N))`.

- Write an entry for the people who use ciach: short, plain sentences on what
  was added, fixed or changed, as they will see it. Aim for one sentence of at
  most 20 words, also when the entries around it are longer. Add a second
  sentence only for an effect that users must know about.
- Start with the change itself, such as "Fix …", "Stop reporting …" or
  "`--remove` now …", not with a definition or a list of edge cases. For a
  fix, say what went wrong before, without a chain of what keeps or uses what:
  "deleting every value of an enum that the remaining code still uses", not
  "leaving an enum without values when only a constructor that it keeps uses
  the enum". For a new or changed behavior, say only what it is now.
- Leave out how it was implemented: no class or method names, internal terms
  or reasoning about the code. Leave the details of a rule to the docs page:
  "Stop reporting the declarations in Pigeon input files that Pigeon generates
  code from."
- Show a new config form by an example, such as
  `{annotation: Story, package: stories}`, rather than by describing its
  keys. Describe a case of code in words that make sense without the code: "a
  member that a class inherits from a mixin".
- Write one entry per change and name every effect that users will notice.
  When you shorten an entry, cut the explanation and keep every change.
- A fix for a bug that the same pull request introduced gets no entry. An
  entry for a breaking change says what changed and links MIGRATION.md, which
  alone holds the steps to adapt.
- Leave the entries of other pull requests alone. A pull request that changes
  another one's unreleased change, such as a follow-up stacked on it, edits
  that entry instead of adding one, and adds its own link after the other:
  `([#193](…), [#195](…))`.
