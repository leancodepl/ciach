---
paths:
  - "README.md"
  - "MIGRATION.md"
  - "website/content/**"
  - "lib/src/cli/args.dart"
  - "lib/src/cli/usage.dart"
---

# User docs

README.md, the docs page in `website/content/docs.md`, the `--help` text and
MIGRATION.md describe what ciach does and how to use it, in short,
easy-to-follow sentences, not how it works inside.

- README.md is the short path through ciach: install, run, read the report,
  the options. It lists every option, which `test/cli/args_test.dart` checks,
  and covers the current version only.
- The docs page holds every detail, in one `##` section per file under
  `website/content/_partials/docs/`, which `website/content/docs.md` includes
  in order. Each README section links to its section there by the id that the
  heading generates. Put a new detail on the docs page, and in README.md only
  when every user needs it.
- Describe an option the same way in README.md, on the website and in
  `lib/src/cli/args.dart`, and change every copy together. When a change adds
  a case to an option's description, give the case a sentence of its own in
  every copy. When you add an option that most setups need, add it to the
  example configs in README.md and `lib/src/cli/usage.dart`.
- Removed options and upgrade steps go in MIGRATION.md, under a heading such
  as "From 0.7 to the next release" until the release names the version.
  Don't guess the number of an unreleased version.
- Notes for library users go in the doc comment of the API that they concern,
  and notes on which tool versions a parser supports go next to that parser.
  Leave out warnings about conventions that a lint already enforces.
- Take sample output from a real run on `example/`, and paste it as it is.
  Never compose it by hand.
- Prefer a sentence and a short list to a long paragraph or a dense table.
  Give each kind of rule its own list item, say a detail once, and don't add
  an example that repeats the options table.
- Keep aligned blocks aligned, such as the trailing `#` comments of a code
  sample, and let each of those comments say plainly what its line does:
  "declarations annotated with `Story`", not "what `@Story()` annotates".
- Check every list of defaults or effects against the code. When the docs
  describe a failure, name every effect that a user can see and where it shows
  up in the output.
- In docs, point at where a value is set rather than copying it.
