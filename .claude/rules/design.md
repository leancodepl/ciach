---
paths:
  - "bin/**"
  - "lib/**"
  - "tool/**"
---

# Design

- Before writing a helper, look for one: in `lib/src/util/` (`CachedMap`,
  `reachability.dart`, `plural.dart`, `extensions.dart`), in
  `package:collection`, `package:path`, `Uri`, `package:xml` and
  `package_config`, in a library's own constants (pro_lsp's `RequestMethod`),
  and in LeanCode's packages (`jaspr_class_scope`). Search sorted data with
  `firstIndexWhereNot` in `lib/src/util/extensions.dart`, or with
  `lastStartingAtOrBefore` in `lib/src/source/symbols.dart`.
- When the same expression or hand-written pattern appears a second time,
  give it a helper and replace every copy; share a function, not a regex
  constant. This covers a filter on a general helper's result:
  `directive.keyword == 'import'` became `Directive.importsIn`.
- Read Dart source through the analysis server (outline, semantic tokens,
  hover) when the answer depends on what a name means, and through the tokens
  of `SourceIndex.tokenAt` when it depends only on the brackets, the commas or
  the neighbors of a name. A file with an unclosed bracket has no such tokens;
  make that answer keep the code. Matching text mistakes a parameter named
  `required` for the keyword. Check what is already cached before you call a
  server request too costly.
- Parse text with `package:petitparser`, not with a `RegExp`, which
  `test/layout_test.dart` forbids in `lib/` and `tool/`. Search a string with
  `parser.toPattern()`. Unlike a regex, a choice never tries its second parser
  after the first one succeeded, so put the longer one first. Use only the API
  of petitparser 7.0, the newest version for the oldest Dart that ciach
  supports.
- Keep each default, rule and fact in one place. When a type takes over a
  check, delete the old copy, or have both places call one predicate, such as
  `analysisRootContains` in `lib/src/util/paths.dart`. Put matching logic on
  the type that owns the concept, such as `EntryPoint.matches`, not in side
  maps. A check that guards correctness belongs in the library API, not only
  in the CLI. A request to unify two code paths ends with one code path.
- Don't write code without a reason: a guard for a case that can't happen (a
  test must fail without each condition), a shortcut that nobody measured, a
  stored copy of a value that you can compute, a field that only carries state
  from one method to another, a value built twice, a one-field JSON object, an
  unused variant, or a factory left over from a refactor. A measured speedup
  still has to pay for its code: saving 3 s of 30 on `xml` didn't justify 50
  lines. Before wrapping a library call or its exception, check what the
  exception already carries.
- Make every combination of an API's options work instead of forbidding one
  with an assert, and keep the API to the fewest options that its callers
  need.
- Name the parameters of a function that takes two values of the same type that
  a call could swap or repeat, such as two paths:
  `scan(rootPath: …, analysisRoot: …)`.
- Don't put one caller's special case into a general function's result, such
  as a `null` placeholder in a list; handle it in that caller.
- When a later step adds to data that an earlier step combined, such as the
  references that conditional-import variants share, combine them again in
  that step.
- Extend an existing helper, such as `runCli` in the tests, instead of adding
  a second way to do the same thing. When a new caller needs it on another
  input, add a variant that takes the input and have the helper call it:
  `_string(key)` calls `_stringAt(at, value)`.
- Reject a wrong input with an error that names the right form.
- Match a declaration that a library provides, such as `@pragma`, by its name
  and by the package that declares it; a project can declare a `pragma` of its
  own. Make the package required, also in config rules. Comments and docs name
  the matched package, as in "`@pragma` from `dart:core`".
- Prefer a general rule to one package's or framework's special case, and say
  in the pull request why a special case stays. Report an idiom that has a
  cleaner replacement, with a hint, instead of skipping it, and report what
  ciach can't remove (obsolete l10n keys) as not removable.
- Findings carry the kind names that `--kinds` filters on.
- Results must not depend on input order. Break ties explicitly, collect
  every match rather than the first one that the server lists, and make sure
  that a repeat-until-stable loop settles.
- Config takes YAML lists and maps with named fields, not a small grammar
  inside a string (`glob:name`), and keeps data such as declaration names in
  values, not keys.
- Don't run `git` or other programs when the environment or the file system
  can answer, and write tooling in Dart, not Node.
- When a LeanCode library forces the same workaround at every call site,
  change the library.
