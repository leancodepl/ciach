{{!
  AI-Provenance:
    model: claude-fable-5-1
    harness: Claude Code
    plugins:
      - lean-ai-provenance
    skills:
      - mark-ai-provenance
}}

## Removing dead code

`--remove` deletes every reported declaration, doc comment and annotations included, after showing what it is about to remove and asking:

```console wrap=false
Found 4 unused declarations in 2 files (scanned 6 files, 44 declarations, 0.5s)
Remove 4 unused declarations? [y/N] y
Removed 4 unused declarations from 2 files.
```

`--force` skips the prompt. With no terminal to confirm on and no `--force`, nothing is removed. Run `dart format` afterward.

Removal acts on whatever the finder reports, so it inherits the same false-positive risk, which `--also overrides` widens considerably. Review the diff, as you would after any automated refactor.

### What goes with a removed declaration

- Its overrides, wherever they live: a call through any subclass would have referenced the member, so they are dead too.
- For an unused parameter, its argument at every call.
- A file left with only `library`, `import` or `part of` directives, an empty file found before removal, and the `import`s and `@docImport`s of them elsewhere. A `library;` whose doc comment held only such a `@docImport` is removed with it. ciach keeps a file that still `export`s, owns a `part` or has an annotated directive. It keeps a file named by an annotated `export`, or by an annotated `import` that is the last directive of its file. It also keeps a file named by a `@docImport` that shares its `///` line with other text, spans several lines, has an `if` condition or is in a `/** */` comment. With `--analysis-root`, or in a pub workspace, it keeps a file that another package names in an `import`, `export` or `@docImport`, and the summary lists it. It also keeps and lists a file that an `import … deferred as` names, because other code can still call `loadLibrary()` on the prefix.
- A class or mixin whose members are all unused and that only `with` or `implements` clauses name is reported and removed whole, from those clauses too, type arguments included. If other code names it, say as a type or after `extends`, if it is the only mixin of `class A = B with M;`, or if a class would lose a supertype that code still uses, only its members go, and the summary lists the emptied declaration.

### Comments next to removed code

A plain `//` comment right above a removed declaration stays, because it may be about the code around it, and the summary lists it with its line so you can check whether it still belongs. An `// ignore:`, `// expect_lint:` or `// cspell:disable-next-line` comment above the declaration, and a `//` comment at the end of its last line, go with it. Any other comment for a tool stays, except a pair around a range.

A pair of `// coverage:ignore-start` and `// coverage:ignore-end`, `// dart format off` and `// dart format on`, or `// cspell:disable` and `// cspell:enable` goes when the removal leaves nothing between the two comments. It stays when code or a comment is left there.

List the pairs of other tools under `range-comments:` in `ciach.yaml`, as the text of each comment without the `//`:

```yaml title="ciach.yaml"
range-comments:
  - start: 'my-tool:off'
    end: 'my-tool:on'
```

Both comments of a pair have to be on lines of their own.

### Report-only findings

Findings that ciach can't remove without breaking the build or changing what the code does are report-only, marked `unsafe to auto-remove — remove manually` and left in place.

| Report-only finding | Why |
| --- | --- |
| A sealed member matched only by type patterns (`--also union-members`) | its `case` arms would need rewriting |
| A used enum whose values are all unused | `enum E {}` doesn't compile |
| An unused enum value before a used one, when code reads the `index` of the enum, or of an `Enum` or `dynamic` value | the `index` of the values after it would change |
| The sole constructor of a live class with `final` fields, or whose superclass needs constructor arguments | the implicit default constructor can't replace it |
| The last constructor that sets a field without an initializer, such as `int count;`, when the field stays | the field would have no value; the hint names the fields to change |
| A primary constructor or its declaring parameters | only part of the class header |
| A member whose override is a declaring parameter, or is in a file the run didn't scan | that override can't be deleted, and would be left overriding nothing |
| An unused parameter in one of the cases that [Unused parameters](#unused-parameters) lists | ciach can't delete every argument for it safely |
| An optional parameter that no call passes | its default value has to replace it in the code |
| A field that code sets but never reads | the code that sets it has to change |
| An instance field whose initializer may have a side effect, such as `final sub = stream.listen(print);`, or a member that such a field overrides | creating an object would no longer run the initializer |
| With `--also overrides`, an override of a member that stays, for example for one of the reasons above or because of `// ciach:ignore` | the class might no longer implement the member |
| A gen-l10n message | gen-l10n would generate it again from the ARB file |
| An asset that [FlutterGen](#generated-files) generated a getter for | the file has to be deleted, and FlutterGen run again |
| A type that only doc comments mention | the links would dangle |

`--remove` deletes a field together with these initializers, because they have no side effect:

- a literal, such as `-1` or `'a'`, an enum value or a type;
- a constant expression, such as `const Duration(seconds: 1)`, and any initializer in an enum or in a class with a `const` constructor;
- a function that isn't called, such as `print` or `(x) => x`;
- a collection or record of these, such as `<int>[]`;
- the initializer of a `late` or static field, which runs only when code reads the field.

A field set to a set with an element such as `const A()`, or to a map with such a key, stays, because the set or map calls the `hashCode` of `A`. A field set to a constant by its name, such as `kDefault`, stays, because ciach can't tell the constant from a getter.
