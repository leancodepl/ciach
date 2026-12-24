---
paths:
  - "**/*.dart"
---

# Comments and names

## Doc comments

- A function's doc comment starts with what the function does or returns
  ("Returns …"), says what a parameter holds when that isn't obvious, and
  gives an example when a term is abstract. Write the example as a short
  snippet of its own, such as `class B extends _A`, not with the names of a
  test fixture. When the snippet needs an explanation of its own, describe
  the case in plain words instead: "a member used on a `dynamic` value", not
  "as `d.save()` does".
- A comment that contrasts two things shows a case where they differ:
  `@DarkPreview()` for a subclass of `Preview`.
- Keep a doc comment about as short as those of its neighbors. Don't add doc
  comments that the member's siblings lack or that repeat the name, and don't
  restate the body, describe the internal steps or say why a caller needs the
  member. Leave the evidence for a claim, such as the SDK code that you read,
  to the pull request.
- Don't send the reader to a declaration in another file ("See [filesUnder]
  for …"). Repeat a shared fragment with `{@template ciach.name}` and
  `{@macro ciach.name}`.
- A class's doc comment says in a few sentences what the class decides; its
  special cases go on the members that handle them.
- A file whose purpose isn't obvious gets a library doc comment.

## Comments

- A comment says what the code can't show: why a condition needs all rather
  than any, whether paths are absolute, how the duplicates that a dedupe
  removes arise, or which known algorithm a loop implements. Give a loop whose
  result isn't obvious a one-line example.
- Define a domain term, such as "variant", where it first appears, and give
  concrete values: "the server names it `extension on String`", not "the
  server's placeholder name".
- A comment doesn't explain Dart, repeat a rule from `.claude/`, argue against
  an alternative that nobody proposed, or retell how the code came to be.
- Put a comment at the code that it explains: a reason why a step is skipped
  goes where the step runs.
- A comment that lists more than a few names, such as the expected findings
  of a fixture, is a `-` list with one item per name or group, under a lead-in
  line for each kind of result. A long inline fixture gets a comment on each
  part.
- Leave a TODO at a workaround for a bug that a later pull request will fix.

## Names

- Name a thing after what it holds or returns, or a constructor after where
  its input comes from, in plain words: `libraryFiles`, `paths`,
  `EntryPoint.fromConfig`. A type that holds the class an annotation creates
  is `AnnotationClass`, not `ResolvedAnnotation`, which names what it came
  from.
- Avoid metaphors (`span` for the files that a directive can choose between),
  data-structure words that don't apply (`tree` for a cache), vague words
  (`checked`, `site`, `hit`, `target`) and compiler jargon (`Trivia`).
- Read the name as a word on its own (`uncut` became `lacksCut`), make sure
  that it can't be read as its opposite (`dead` for containers not yet proven
  live), and avoid stutter (`button-button`).
- A name claims no more than the code does, and doesn't list cases either:
  `_directiveEnd` for a function that skips some directives and
  `_libraryImportOrPartOfEnd` were both rejected.
- When two fields hold nearly the same data, make the difference show in
  their names. Call one concept by one word in every identifier and label:
  `SubtypeEntryPoint` and `publicMethodsOfSubtypes`, not
  `publicMethodsOfSubclasses` beside them.
- Name a predicate after the property that the caller tests (`isDeclaration`),
  not after the case that prompted it (`isUnitTest`). Make every value of an
  enum answer the same question.
- When a name confuses a reader, rename it instead of lengthening its comment.
  Describe what the code does in one sentence, pick a few words from it, and
  use them in every identifier, comment and test that used the old words.
  Don't add one qualifier per review round ("maybe-dead", "pending").
