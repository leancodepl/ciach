{{!
  AI-Provenance:
    model: claude-fable-5-1
    harness: Claude Code
    plugins:
      - lean-ai-provenance
    skills:
      - mark-ai-provenance
}}

## Packages and monorepos

### Library packages

By default, ciach checks the API of every package, which suits an app. But it can't see importers outside the analysis. So list in `exported-packages` the packages that code outside the analysis imports, such as one published to pub.dev or used as a git dependency. ciach then doesn't report what other packages can import from them: the libraries under `lib/` outside `lib/src/`, what they export (`show`/`hide` respected), and the members of each type that their declarations expose, such as in a return type, a field or a supertype. When a signature doesn't name the type that a caller gets, such as with `dynamic`, a bare `Function`, a type parameter or no type, the types in the body count too.

Each entry is a glob of a package directory, relative to the scanned path. `'**'` matches every package:

```yaml title="ciach.yaml"
exported-packages: [packages/shared_api]
```

`-v` says which packages are left out.

### Monorepos

When you scan a directory in a package, as in `ciach lib`, ciach counts the uses in the whole package, such as in `bin/` and `test/`, but reports and removes only what is in the directory.

In a monorepo where sibling packages depend on this one by `path:`, their calls are invisible, so a declaration used only from them reads as dead. `--analysis-root` widens where references are counted, and nothing else:

```console title="monorepo"
$ ciach pkgs/core --analysis-root .    # scan pkgs/core, count uses from the whole repo
```

What is scanned, reported and removed, `--include`/`--exclude` and `ciach.yaml` discovery stay on the scanned package. The root must contain that package. The whole repository gets analyzed, so the run is slower.

A pub workspace needs no setting: when you scan one member, ciach analyzes the whole workspace and counts the uses in every member. With `--analysis-root` set to the path of the member itself, the run is faster, but the uses in the other members outside their `lib/`, such as in `bin/` or `test/`, don't count.

Without `--analysis-root`, `-v` notes a package in the same git repository whose uses are not counted although it depends on the scanned one by `path:`, and names the `--analysis-root` that would count them.
