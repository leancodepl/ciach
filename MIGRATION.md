# Migrating

## From 0.8 to 0.9

### More findings

ciach now also reports optional parameters that no call passes, and fields that
code sets but never reads. These findings count toward `--set-exit-if-changed`,
which is on by default in CI, so a check that passed with 0.8 can fail.
`--remove` keeps them. Change the code yourself, or mark what you want to keep
with [`// ciach:ignore`](https://ciach.leancode.co/docs#ignore-markers).

### Scans of a directory in a package

A scan of a directory in a package, such as `ciach lib`, now takes the whole
package into account:

- It reads the `ciach.yaml` of the package. If that file sets `remove: true` and
  `force: true`, the scan deletes code without a prompt. Pass `--no-config` to
  ignore the file.
- It needs `dart pub get`, as a scan of the whole package does.

## From 0.7 to 0.8

### Operators are reported by default

ciach now finds the uses of operators, so it reports an unused operator like
any other method, and `--also operators` is gone. Drop `operators` from
`--also` and from `also:` in `ciach.yaml`. To keep an operator that ciach
reports, mark it with [`// ciach:ignore`](https://ciach.leancode.co/docs#ignore-markers). Code
that uses ciach as a library drops the `skipOperators` argument of
`FinderOptions`.

### Stricter command line

ciach now reads its command line with the `config` package, which rejects
some forms that it accepted before. Change scripts and CI steps as follows:

- Separate a short option from its value: `-j 4` or `-j=4`, not `-j4`.
- Give an option that takes one value, such as `--format`, only once. A
  repeatable option, such as `--exclude`, can still be given several times.
- Name at most one package path, and leave out a `--` before it.

## From 0.6 to 0.7

### Removed options

Options from 0.6 are errors now, on the command line and in `ciach.yaml`.
Each error says what to use instead:

| Old option | Use instead |
| --- | --- |
| `--overrides`, `--operators` | `--also overrides`, `--also operators` |
| `--report-tojson` | `--also tojson` |
| `--unused-union-members` | `--also union-members` |
| `--no-exported` | `--exported-packages '**'` |
| `--generated-suffix <suffix>` | `--generated-glob '**/*<suffix>'` |
| `--fail-public`, `--exported` and the `--no-` forms above | nothing: that is the default now |
| `--no-fail-public` | nothing: every finding counts toward the exit code now |

In `ciach.yaml`, the same goes for the keys: `overrides: true` becomes
`also: [overrides]`, and `exported: false` becomes `exported-packages: ['**']`.

### What only dead code references is reported by default

In 0.6, a helper called only by dead code showed up only after that code was
removed and ciach ran again, unless you passed `--transitive`. Now ciach
reports it in the same run, and dead cycles too, each naming what it is only
referenced from. To report only what nothing references at all, as before:

```yaml
# ciach.yaml
transitive: false
```

See [Transitively dead code](README.md#transitively-dead-code).
