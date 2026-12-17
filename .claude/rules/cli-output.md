---
paths:
  - "bin/**"
  - "lib/src/cli/**"
  - "lib/src/report/**"
---

# CLI output

- Say what happened and, if needed, what to do. Leave out the reasoning, and
  don't add a line that repeats what the output already shows.
- Put option names, config keys, values and code in backticks, so that the
  reader sees where each one starts and ends.
- List file locations one per line under a lead-in line, never joined with
  commas, and check the result with long, real paths.
- Build a line from a list of the parts that apply, joined with one
  separator, as the finding rows do (`columns.join('  ')` in
  `lib/src/report/text_report.dart`). Don't give each optional part its own
  leading spaces and a `''` fallback.
- Write counts with `plural(n, 'file', 'files')` from
  `lib/src/util/plural.dart`, never "(s)".
- An option's help text says in one or two sentences what the option is for
  and what its default is. Its placeholder looks like the other options'
  placeholders (`--kinds=<kind,kind>`), and a repeatable option is described
  in the singular.
- Report a problem once, on the class, mixin, extension or enum that has it,
  with a short hint that doesn't list its members.
