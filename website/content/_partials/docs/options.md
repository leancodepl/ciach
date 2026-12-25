{{!
  AI-Provenance:
    model: claude-fable-5-1
    harness: Claude Code
    plugins:
      - lean-ai-provenance
    skills:
      - mark-ai-provenance
}}

## Options

| Flag | What it does |
| --- | --- |
| `--no-public` | Report private declarations only. Cheapest mode. |
| `--exported-packages <glob>` | Packages that code outside the analysis imports, such as one published to pub.dev, whose API is not reported. |
| `--remove`, `--force` | Delete what was found after confirming. `--force` skips the prompt. |
| `-f, --format <fmt>` | text, json, github, azure, teamcity, sarif, checkstyle or gitlab. |
| `--set-exit-if-changed` | Exit 1 when anything is found. On by default in CI. |
| `-k, --kinds <list>` | Restrict to declaration kinds, e.g. `class,function,method`. |
| `-i, --include <glob>`, `-e, --exclude <glob>` | Include or exclude file globs. References are still counted from everywhere. |
| `--analysis-root <path>` | Count references from a whole monorepo, not just the scanned package. What is scanned and removed is unchanged. Defaults to the root of the package that the scanned path is in, or, for a pub workspace member, to the root of the workspace. |
| `--no-transitive` | Report only declarations that nothing uses, and list only those that tests use directly as test-only. By default, a declaration used only by other dead code is reported too, naming what uses it, and declarations that only test-only code uses are listed as test-only. |
| `--also overrides,tojson,union-members` | Opt back into a category skipped by default. |
| `--generated` | Scan generated files too. |
| `-v, --verbose` | Narrate the run on stderr with timings. |

`ciach --help` describes every option; so does the [options table](https://github.com/leancodepl/ciach#options) in the README.
