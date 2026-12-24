# Writing

These rules apply to every sentence that you write: doc comments, code
comments, test names, messages, `--help`, README.md, the website, the
changelog, pull request descriptions and review replies.

- Write full sentences that read right the first time. Keep "that", "which",
  articles and verbs: "the statement that the symbols belong to", not "the
  statement the symbols belong to". Don't stack nouns ("analysis server plugin
  entry point"); use a verb ("called by the analysis server").
- Give a sentence one idea. Short means fewer ideas, not fewer words per idea:
  split a sentence that stacks clauses.
- Say things literally. Avoid stilted or figurative phrases such as "X, less
  the Y", "every X but Y" (write "except"), "gives way to", "is dead with",
  "reads as unused" or "knows a CI runner from a terminal", and don't let a
  phrase that you like spread through the pull request.
- Don't add a case with "so does", "so do", "so is" or "so are", also not as a
  sentence at the end of an existing comment. Rewrite the text so that one
  sentence names the cases, or repeat the verb: "ciach keeps a file that
  `export`s or owns a `part`", not "A file that `export`s stays, and so does
  one that owns a `part`".
- Make every reference clear. Write "too", "also", "both", "there" or "the
  change" only when the same sentence names what they refer to. Don't leave
  out a predicate ("each member is a finding, but they aren't"), and don't use
  a pronoun that could mean two things. In a doc comment, name the parameters
  that you mean: `[rootPath]`.
- Use the Dart spec's terms ("mixin application class"), not analysis server
  enum names (`CLASS_TYPE_ALIAS`), and no term that you coined, such as "walk"
  for a recursive pass, also not in an identifier. In user docs, say what
  happens to the user's code: "the `import`s of it are removed", not "the
  directives that named it are dropped".
- State what always happens as a fact. Write "may" only for what really
  varies.
- Check what a sentence suggests that ciach does ("are generated" suggests
  that ciach generated the files), and whether it can be read a second way
  ("on the line before a declaration or after it").
- Don't pad. Leave out a clause or an example that the rest of the sentence
  already covers, and the history of which version added what. The `sdk:`
  constraint in `pubspec.yaml` says what is supported, so leave out notes
  about versions that every supported setup has.
- Don't repeat a word a few words after you used it ("Detect CI. In CI, …").
- Use US spelling, and a neutral tone in docs: "the marker says that they are
  kept on purpose", not "you said so".
- When a change makes any text untrue, whether a comment, the docs, the help
  text or the pull request description, fix that text in the same change.
