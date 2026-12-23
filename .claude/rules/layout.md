---
paths:
  - "bin/**"
  - "lib/**"
  - "test/**"
  - "tool/**"
---

# Layout

- `lib/src/` is organized by the stage of a scan, as the library doc of
  `lib/src/finder.dart` maps it; keep that map current when a directory is
  added or renamed. Put new code in the directory of its stage, never at the
  `lib/src/` root, and handle a stage's failures inside that stage.
- Tests mirror the layout under `test/`, with the end-to-end runs that drive
  `Ciach` against `example/` in `test/finder/` and shared helpers in
  `test/support/`.
- Name a file after what it holds, one concern per file: one report format
  per `report/<format>_report.dart`. A new helper goes in a file whose name
  covers it, also when a similar helper already sits in a file about
  something else.
- A general-purpose helper goes in `lib/src/util/`, not in a private
  extension in the first file that needs it. New code that `bin/ciach.dart`
  calls goes in `lib/src/cli/`.
- A lower layer doesn't import a higher one: a doc link to a higher-layer name
  goes in backticks instead of an import. Some existing imports break this,
  such as `conventions/` importing `collect/candidates.dart`; don't add more.
- Mark committed generated files as `linguist-generated` in `.gitattributes`.

## File size

`test/file_size_test.dart` fails when a Dart file grows past its limit. Split
in the pull request that pushes a file past it, by responsibility, not by line
count:

- Pull out a concern with its own state and name, such as the cross-library
  recovery, or move a helper onto the type that owns its data
  (`DeadSpans.referrersAmong`).
- Give each variant its own file, as the report formats have. When the
  subclasses of a sealed class are about 40 lines or longer each, give each
  one a `part` file of the sealed class's library, as the entry-point rules
  in `conventions/` do; keep shorter subclasses next to the sealed class.
- Split a function that has several loops or phases into named steps.
- Code that moves keeps its upstream names and wording, and a file that only
  moves keeps its content and header.

## AI-Provenance headers

A file created in a session names the model that created it, whatever model
wrote the code that it was split out of. A file that only moved or was
renamed keeps its header. Never copy a model id from another file.
