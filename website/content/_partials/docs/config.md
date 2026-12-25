{{!
  AI-Provenance:
    model: claude-fable-5-1
    harness: Claude Code
    plugins:
      - lean-ai-provenance
    skills:
      - mark-ai-provenance
}}

## Configuration file

Every option except `--help`, `--completion`, `--version`, `--config` and `--no-config` can live in a `ciach.yaml` in the package root, keyed by its long name without the `--`, plus `path` for the positional argument:

```yaml title="ciach.yaml"
public: false                     # --no-public
analysis-root: ..                 # --analysis-root
exported-packages: [packages/api] # see Library packages
exclude: ['test/**', 'tool/**']   # a repeatable option takes a list, or one string
kinds: [class, function, method]
format: github
set-exit-if-changed: true
entry-points:                     # config file only; see Entry points
  - name: bootstrap
    glob: 'lib/src/isolate.dart'
range-comments:                   # config file only; see Comments next to removed code
  - start: 'my-tool:off'
    end: 'my-tool:on'
```

The command line wins over the file, and the file over the default. A repeatable option on the command line replaces the file's list. An unknown key or a wrong type is an error naming the file and the key. ciach looks for the file in the scanned path. When that is a directory in a package, as in `ciach lib`, it takes the nearest `ciach.yaml` above it, up to the package root. It never reads the file of another package or of the workspace root, so each package in a monorepo owns its config. `--config <path>` reads a file from elsewhere, and `--no-config` ignores the file.

Globs are relative to the scanned path. In a `ciach.yaml` that ciach finds above that path, they are relative to the directory of the file, or to the `path` in it. ciach doesn't scan that `path`, because the command line names another one.

A relative `analysis-root` starts at the working directory. In a file above the scanned path, it also starts at the directory of the file, and ciach counts the uses in the directory that contains both.

Options from earlier versions are errors that say what to use instead. [MIGRATION.md](https://github.com/leancodepl/ciach/blob/main/MIGRATION.md) lists them.
