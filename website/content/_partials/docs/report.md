{{!
  AI-Provenance:
    model: claude-fable-5-1
    harness: Claude Code
    plugins:
      - lean-ai-provenance
    skills:
      - mark-ai-provenance
}}

## Reading the report

```console wrap=false
lib/user.dart
  12:13  constructor  UsedClass.named  (public)
  27:14  property     UsedClass.shout  (public)
  36:8   method       UsedClass.unusedMethod  (public)
  39:13  field        UsedClass._unusedField  (private)

Found 4 unused declarations in 1 file (scanned 1 file, 12 declarations, 1.2s)
```

An unused class, mixin, extension, extension type or enum is reported once, without its members. An enum that is used while none of its values are is reported once too, and never removed: an enum needs at least one value.

### Doc-only findings

A declaration that only dartdoc `[Xxx]` links mention gets a section of its own, in every format:

```console wrap=false
Referenced only from doc comments (1) · not counted, never removed
lib/greeting.dart
  40:6  function  docOnlyMentioned  (public)
```

They never count toward `--set-exit-if-changed`, `--remove` never touches them, and `-f github` gives them a `::notice` rather than a `::warning`. Drop the doc link to have one reported as unused.

An extension with a used member is not listed. A type that only doc comments mention, and whose members are unused, is reported once as a finding. `--remove` leaves it alone while doc comments still link to it.

### Test-only findings

A declaration that only tests use gets a section of its own too:

```console wrap=false
Used only in tests (2) · not counted, never removed
lib/scenarios/test_only.dart
  54:7  class   OnlyTestsConstruct  (public)
  67:8  method  Mixed.onlyTestsCall  (public)
```

The tests are the files in a package's `test/`, `integration_test/`, `test_driver/` and `patrol_test/` directories, and in the directory that `test_directory` under `patrol:` in `pubspec.yaml` names. A package that holds code for the tests of other packages, such as fakes in the `lib/` of a `test_utils` package, has that code outside its test directories, so it is reported; leave its files out with `--exclude`. A type that only tests use is reported once, without its members.

A declaration that only test-only code uses, such as a private helper of a test-only method, is test-only too, and its finding names what it is only referenced from: `(only referenced from test-only startsChain (lib/scenarios/test_only.dart:88))`. With `--no-transitive`, only the declarations that tests use directly are test-only.

These findings follow the same rules as doc-only ones: they never count toward `--set-exit-if-changed`, `--remove` never touches them, and `-f github` gives them a `::notice`. A declaration marked `@visibleForTesting` from `package:meta`, or a member of a type marked with it, is not reported, and neither is what it uses. If such a declaration is not used at all, it is reported as unused.

### Empty files

A file with nothing but comments and `library`, `import` or `part of` directives gets a section too:

```console wrap=false
Empty files (2) · nothing but comments and library, import or part-of directives
lib/legacy/helpers.dart
lib/web.dart  (a conditional-import variant: remove its `if` clause and the file by hand)
```

These count toward `--set-exit-if-changed`. `--remove` deletes them with the `import`s of them, except a conditional-import variant, which is left to you.

### Transitively dead code

A declaration used only by other dead code is reported in the same run, and so are dead cycles: declarations that only reference each other.

```console wrap=false
lib/report.dart
  12:6  function  _build      (private)
  20:6  function  _formatRow  (private)  (only referenced from dead _build (lib/report.dart:12))
  40:6  function  _ping       (private)  (only referenced from dead _pong (lib/report.dart:42))
  42:6  function  _pong       (private)  (only referenced from dead _ping (lib/report.dart:40))
```

Each such finding names what it is only referenced from, so a chain can be judged by its root: `-f json` lists every finding a declaration depends on under the `onlyReferencedFrom` key, and the other formats show the first and a count. A report-only finding stays in the code, so what it references stays used. `--no-transitive` reports only what nothing references at all; the rest shows up after a removal and another run.

### Unused parameters

A parameter that the body of its function, method or constructor never reads is reported with the kind `parameter`:

```console wrap=false
lib/scenarios/unused_parameters.dart
  26:28   parameter  _sum.unused  (private)
  75:31   parameter  _Cache._store.stamp  (private)
  81:33   parameter  _Ledger._post.memo  (private)  (unsafe to auto-remove — remove manually)  (also remove its argument at every call)
  134:15  parameter  _Shelf._put.item  (private)

Found 4 unused declarations in 1 file (scanned 1 file, 14 declarations, 1.1s)
```

`--remove` deletes such a parameter together with its argument at every call. The finding is report-only, with the hint `also remove its argument at every call`, when ciach can't delete every argument safely:

- in an instance method that code can call through `dynamic`, which leaves no reference: a public one, a private one that its library calls that way, and a private one in a library with parts;
- when a call passes an argument other than a parameter or a value [without a side effect](#report-only-findings). Deleting any other argument could drop a side effect;
- when the parameter's type names a type parameter that a call infers from the argument: one of the function, as `T` in `void add<T>(T item)`, or the class type parameter of a constructor;
- when the doc comment links to the parameter, as `[level]` does;
- when a subclass passes it on as `super.x`;
- when the function is in a file that a conditional import chooses, because the same calls also run the function in the other files. A private function has no such calls;
- when a call is in a file that the run doesn't scan.

After you remove a report-only parameter, the analyzer flags each call that still passes the argument, except a call through `dynamic`, which fails at runtime.

An optional parameter that the code uses but that no call passes is reported with the same kind. It always has its default value, or `null` without one:

```console wrap=false
lib/scenarios/unsupplied_parameters.dart
  14:46  parameter  show.indent  (public)  (unsafe to auto-remove — remove manually)  (no call passes it: replace it with its default value)
  18:49  parameter  count.last  (public)  (unsafe to auto-remove — remove manually)  (no call passes it: replace it with its default value)
  22:47  parameter  run.onDone  (public)  (unsafe to auto-remove — remove manually)  (no call passes it: replace it with its default value)
```

This finding is always report-only, because the default value has to replace the parameter in the code. Such a parameter is not reported in these cases:

- when a call that passes it may exist but ciach can't tell: a file uses a member of the same name through `dynamic`, an annotation calls the constructor, or the function is in a file that a conditional import chooses;
- when the parameter is positional and a call has an argument such as `[]`;
- when nothing calls the function;
- when the constructor only passes the parameter to `super(…)`, as it does with `key` in `Button({Key? key}) : super(key: key)`, or to a `this(…)` that passes it to the superclass;
- when a subclass passes it as `super.x`.

A parameter of either kind is not reported when something other than the calls fixes the signature, such as an interface or a function type, and in a few other cases:

- in a member that overrides another one, also without `@override`, a member that another one overrides, a member that a subclass inherits to implement an interface, a `call` method, and an abstract or `external` member;
- in a setter, which needs exactly one parameter;
- in a constructor of a class that a mixin application class such as `class B = A with M;` extends;
- in a constructor that a subclass calls without writing `super(…)`, or that an enum value without arguments calls;
- in a function that code tears off, as `list.forEach(log)` does, and in an entry point;
- a parameter named `_` or `super.x`;
- `this.x` and a declaring parameter of a primary constructor, which are fields, unless they are optional and no call passes them;
- in a function that is reported as unused, also as a member of an unused class, or that a `// ciach:ignore` marker keeps.

### Never-read fields

A field that code sets but never reads is reported with the kind `field`:

```console wrap=false
lib/scenarios/never_read_fields.dart
  19:17   field  Person.middleName  (public)  (unsafe to auto-remove — remove manually)  (set but never read)
  20:16   field  Person.suffix  (public)  (unsafe to auto-remove — remove manually)  (set but never read)
  35:13   field  Counter.initial  (public)  (unsafe to auto-remove — remove manually)  (set but never read)
```

These uses of a field don't read it:

- setting it: `this.x` or `super.x` in a constructor, `x = 1` in an initializer list, the argument `x: 1`, and a statement such as `a.x = 1;`, `x += 1;` or `x++;`;
- copying it into the same field, as `x: x ?? this.x` does in a `copyWith` method, and `x = other.x;`;
- a use in dead code or in a doc comment.

Any other use reads the field, also in `==`, `hashCode`, `toString`, the `props` of `Equatable`, generated code or a test.

This finding is always report-only, because the code that sets the field has to change too. ciach reports only the field, and not also its `this.x` parameter that no call passes. Such a field is not reported when something that ciach can't see may read it:

- when it overrides or implements another member, or a subclass overrides it or inherits it to implement an interface;
- when a file uses a member of the same name through `dynamic`;
- when an annotation is, or holds, an instance of its class or of a subclass, which a code generator can read;
- when its library names a `part` file that doesn't exist, such as a `.g.dart` file that isn't generated yet;
- when it is `external`, or in a file that a conditional import chooses.

### Not analyzed

If the analysis server fails on a declaration or a file, the run goes on. That code is kept and listed under "Not analyzed" (`problems` in JSON); `-v` adds the stack traces. When the server fails on a type, the members of the type are kept too.

A file that can't be read, for example because of its permissions, is listed under "Not analyzed" as well. In a scan of a pub workspace member or of a directory in a package, a directory outside the scanned path that can't be listed also appears there. The uses in such files and directories are not counted: code that nothing else uses is reported as unused, and `--remove` deletes it.

If the server doesn't answer a request within a minute, ciach stops with an error and removes nothing. This can happen when a file changes during the run.
