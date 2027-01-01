## Unreleased

- Warn about `// ciach:ignore` markers, ranges and `// ciach:ignore-file` that
  are not needed, because ciach reports nothing without them.
  ([#280](https://github.com/leancodepl/ciach/pull/280))
- Stop reporting a parameter that no call passes when a constructor only passes
  it to the superclass through `this(…)`, as a widget does with `key`.
  ([#285](https://github.com/leancodepl/ciach/pull/285))
- Fix a `// ciach:ignore` marker or an annotation at a declaring parameter of a
  primary constructor, which also hid the unused ones after it.
  ([#287](https://github.com/leancodepl/ciach/pull/287))
- Make scans of large apps that declare `call` methods and operators faster.
  ([#286](https://github.com/leancodepl/ciach/pull/286))
- Find unused translations faster. A scan of an app with thousands of messages
  can take a third of the time.
  ([#284](https://github.com/leancodepl/ciach/pull/284))
- Stop reporting a translation that is used only through a class declared as
  `class Fake implements Alias`, where `Alias` is a `typedef` of the
  localizations class.
  ([#284](https://github.com/leancodepl/ciach/pull/284))
- Stop reporting, and deleting with `--remove`, a superclass constructor that a
  primary constructor calls without `super(…)`.
  ([#289](https://github.com/leancodepl/ciach/pull/289))
- Report the unused translations in a file that is named like generated code,
  such as `app_localizations.gen.dart`, or whose `header` in `l10n.yaml` says
  that it is generated.
  ([#290](https://github.com/leancodepl/ciach/pull/290))
- Report the unused translations of a package in `exported-packages` when no
  other package can use its localizations class.
  ([#291](https://github.com/leancodepl/ciach/pull/291))

## 0.9.0

- **Breaking:** A scan of a directory in a package, such as `ciach lib`, now
  reads the `ciach.yaml` of the package. With `remove: true` and `force: true`
  in that file, it deletes code without a prompt. See
  [MIGRATION.md](MIGRATION.md).
  ([#256](https://github.com/leancodepl/ciach/pull/256))
- Fix ciach misreading several directives on one line, directives with
  annotations, and directives inside strings, which made `--remove` break the
  code.
  ([#215](https://github.com/leancodepl/ciach/pull/215))
- `--remove` with `--analysis-root`, or in a pub workspace, keeps an empty file
  that another package imports or exports, and lists it.
  ([#215](https://github.com/leancodepl/ciach/pull/215),
  [#217](https://github.com/leancodepl/ciach/pull/217))
- Fix a scan of one pub workspace member reporting, and `--remove` deleting,
  code that another member uses outside `lib/`. Such a scan can take longer
  now.
  ([#217](https://github.com/leancodepl/ciach/pull/217))
- Report optional parameters that no call passes. `--remove` keeps them.
  ([#218](https://github.com/leancodepl/ciach/pull/218),
  [#248](https://github.com/leancodepl/ciach/pull/248))
- Stop reporting an unused parameter that an interface of a subclass needs.
  ([#218](https://github.com/leancodepl/ciach/pull/218))
- Fix a scan waiting two minutes for a file that it doesn't cover.
  ([#218](https://github.com/leancodepl/ciach/pull/218))
- Fix `--remove` breaking the build by deleting a parameter that `super.x` or a
  variant of a conditional import needs.
  ([#220](https://github.com/leancodepl/ciach/pull/220))
- Report fields that code sets but never reads. `--remove` keeps them.
  ([#221](https://github.com/leancodepl/ciach/pull/221))
- Scan packages with many private types, such as Flutter apps, faster.
  ([#223](https://github.com/leancodepl/ciach/pull/223),
  [#278](https://github.com/leancodepl/ciach/pull/278))
- List under "Not analyzed" the files and directories whose uses ciach can't
  count because it can't read them.
  ([#222](https://github.com/leancodepl/ciach/pull/222))
- Fix `--remove` breaking the build by deleting a constructor that a field
  without an initializer needs. The report names the field.
  ([#226](https://github.com/leancodepl/ciach/pull/226))
- Fix `--remove` deleting a used extension, mixin or class when one of its
  methods declares a function in its body.
  ([#228](https://github.com/leancodepl/ciach/pull/228))
- Fix `--remove` deleting a used static member of a subclass because it has the
  name of an unused static member of the superclass.
  ([#232](https://github.com/leancodepl/ciach/pull/232))
- Fix `--remove` breaking the build by deleting every value of an enum that the
  remaining code still uses.
  ([#233](https://github.com/leancodepl/ciach/pull/233))
- Fix `--remove` deleting a class that only a redirecting factory in another
  file, such as `factory Shape() = Circle;`, uses.
  ([#234](https://github.com/leancodepl/ciach/pull/234))
- Stop reporting code in directories whose name starts with a dot, such as
  `.github`, and skip the git worktrees in them.
  ([#235](https://github.com/leancodepl/ciach/pull/235))
- Stop listing an extension as referenced only from doc comments when one of its
  members is used.
  ([#236](https://github.com/leancodepl/ciach/pull/236))
- Fix `--remove` deleting a constructor that code uses only through a class such
  as `class Mix = Base with M;`.
  ([#237](https://github.com/leancodepl/ciach/pull/237))
- Fix `--remove` deleting used code in a package that was scanned before at
  another path, such as another git worktree.
  ([#238](https://github.com/leancodepl/ciach/pull/238))
- Fix `--remove` breaking the build by deleting a deferred import whose prefix
  the remaining code uses to call `loadLibrary()`.
  ([#240](https://github.com/leancodepl/ciach/pull/240))
- Fix `--remove` leaving behind `@docImport`s that name a file that it deleted.
  ([#241](https://github.com/leancodepl/ciach/pull/241))
- Fix `--remove` deleting unused fields of FFI structs, which changed the memory
  layout that native code expects.
  ([#242](https://github.com/leancodepl/ciach/pull/242))
- Fix `--remove` deleting an interface or mixin that connects a class to a
  supertype that is still used, as `Mid` does in `class Mid implements Base {}`.
  ([#243](https://github.com/leancodepl/ciach/pull/243))
- Fix `--remove` breaking the build by deleting a member that a mixin
  application class, such as `class A = B with M implements I;`, needs to
  implement an interface.
  ([#245](https://github.com/leancodepl/ciach/pull/245))
- Fix `--remove` deleting a `call` method that code uses through an override, or
  only on the result of another call, as in `a(1)(2)`.
  ([#247](https://github.com/leancodepl/ciach/pull/247))
- `--remove` now also deletes an unused parameter when a call that passes it is
  inside a string, such as `'${greet('Ann', 1)}'`.
  ([#248](https://github.com/leancodepl/ciach/pull/248))
- Fix `--remove` changing the `index` of the enum values after a removed one,
  when code reads it.
  ([#244](https://github.com/leancodepl/ciach/pull/244))
- Fix `--remove` deleting an unused field whose initializer may have a side
  effect, such as `final sub = stream.listen(print);`.
  ([#246](https://github.com/leancodepl/ciach/pull/246))
- `--remove` now also deletes an unused parameter whose argument is an enum
  value, a type, a function or a collection of constants.
  ([#246](https://github.com/leancodepl/ciach/pull/246))
- Fix `--remove` deleting a used operator when an extension declares the same
  operator for the same value.
  ([#249](https://github.com/leancodepl/ciach/pull/249))
- Fix the scan never finishing when an unnamed extension on a type such as
  `Object` or `Iterable` declares an operator or a `call` method.
  ([#250](https://github.com/leancodepl/ciach/pull/250))
- Fix `--also overrides --remove` breaking the build by deleting an override of
  a member that stays.
  ([#251](https://github.com/leancodepl/ciach/pull/251))
- With a format other than `text`, print the summary of `--remove` to stderr, so
  that stdout holds only the report.
  ([#252](https://github.com/leancodepl/ciach/pull/252))
- Fix `--remove` deleting used declarations, and those that `// ciach:ignore`
  keeps, after a string such as `'${path.replaceAll(r'\', '/')}'`.
  ([#253](https://github.com/leancodepl/ciach/pull/253))
- `// ciach:ignore` and `// ciach:ignore-start` keep a parameter that they mark,
  instead of warning that they keep no declaration.
  ([#254](https://github.com/leancodepl/ciach/pull/254))
- Fix a scan of a directory in a package, such as `ciach lib`, reporting, and
  `--remove` deleting, code that the rest of the package uses. Such a scan now
  also needs `dart pub get`.
  ([#255](https://github.com/leancodepl/ciach/pull/255))
- With `--analysis-root`, or in a pub workspace, ciach now counts the uses in
  every directory such as `.github` under the analysis root. It used to report
  code that only a script in such a directory uses.
  ([#255](https://github.com/leancodepl/ciach/pull/255))
- `--exported-packages` now also works in a scan of a directory in a package,
  such as `ciach lib`.
  ([#256](https://github.com/leancodepl/ciach/pull/256))
- Report the unused members of an enum that is used only through `values`,
  instead of the whole enum as unsafe to remove.
  ([#260](https://github.com/leancodepl/ciach/pull/260))
- Fix `--remove` deleting a class that a package exports by a URI in several
  strings, such as `export 'src/' 'a.dart';`.
  ([#258](https://github.com/leancodepl/ciach/pull/258))
- Stop naming the config file and the key twice in the error for an annotation
  under `entry-points` without a valid `package`.
  ([#266](https://github.com/leancodepl/ciach/pull/266))
- Report unused parameters that are declared as functions, such as
  `int callback(int x)`.
  ([#267](https://github.com/leancodepl/ciach/pull/267))
- Fix `--remove` deleting used code when a file such as `package_config.json`
  changed during the scan, as `dart pub get` does. ciach now scans again.
  ([#273](https://github.com/leancodepl/ciach/pull/273))

## 0.8.0

- **Breaking:** The command line is stricter: `-j4`, an option that takes one
  value given twice, a second path, and `--` are errors now. See
  [MIGRATION.md](MIGRATION.md). `--help` has a new layout, usage errors are
  worded differently, and `--completion <shell>` prints a shell completion
  script.
  ([#197](https://github.com/leancodepl/ciach/pull/197))
- **Breaking:** Unused operators are reported by default, and
  `--also operators` is removed. `==`, and any operator that overrides one
  from the SDK or another package, is never reported. See
  [MIGRATION.md](MIGRATION.md).
  ([#157](https://github.com/leancodepl/ciach/pull/157))
- Fix `--remove` deleting unused members of a type that only doc comments
  mention, when a file changed during the run. ciach now also stops with an
  error when the analysis server doesn't answer within a minute, instead of
  waiting forever.
  ([#210](https://github.com/leancodepl/ciach/pull/210))
- Fix code that is in use being reported as unused, and deleted by `--remove`,
  when ciach started before the analysis server had read the package. With
  Dart 3.14, most scans never ended.
  ([#213](https://github.com/leancodepl/ciach/pull/213))
- `--remove` now deletes a pair of range comments, such as
  `// coverage:ignore-start` and `// coverage:ignore-end`, when it removes all
  the code between them. List the pairs of other tools under
  `range-comments` in `ciach.yaml`, such as
  `{start: 'my-tool:off', end: 'my-tool:on'}`.
  ([#130](https://github.com/leancodepl/ciach/pull/130))
- Fix `--remove` leaving an empty file behind when the only file that named
  it, in a conditional import, was deleted in the same run. Whether that
  happened depended on the names of the files.
  ([#211](https://github.com/leancodepl/ciach/pull/211))
- The analysis server that ciach starts sends no Dart analytics, so a run
  on a machine with analytics on ends 2 to 3 seconds sooner.
  ([#198](https://github.com/leancodepl/ciach/pull/198))
- Stop reporting a member that a class inherits from a superclass or a mixin
  to implement an interface. `--remove` deleted it and broke the build. A
  call through one interface of a class now also keeps the members of the
  same name in its other interfaces.
  ([#191](https://github.com/leancodepl/ciach/pull/191))
- Add `annotation` rules to `entry-points`. The rule
  `{annotation: Story, package: stories}` keeps every declaration annotated
  with `Story`, with a subtype of it, or with a constant that holds one.
  ([#180](https://github.com/leancodepl/ciach/pull/180))
- Stop reporting a declaration annotated with a constant that holds a Flutter
  `Preview` or `MultiPreview`, such as `@preview` for
  `const preview = Preview();`.
  ([#180](https://github.com/leancodepl/ciach/pull/180))
- Report the declarations that only tests use in a section of their own,
  under `testOnly` in JSON and with a lower severity in CI formats. They
  don't count toward `--set-exit-if-changed`, `--remove` keeps them, and
  declarations marked `@visibleForTesting` are not reported.
  ([#193](https://github.com/leancodepl/ciach/pull/193),
  [#195](https://github.com/leancodepl/ciach/pull/195))
- `--no-public` now also reports the unused members of a private type,
  unless other packages can reach the type through a public declaration.
  ([#135](https://github.com/leancodepl/ciach/pull/135))
- ciach now reports a parameter that the body of its function, method or
  constructor never reads, with the kind `parameter`. Such a finding counts
  toward `--set-exit-if-changed`.
  ([#156](https://github.com/leancodepl/ciach/pull/156))
- `--remove` now deletes an unused parameter together with its argument at
  every call. A parameter whose arguments it can't all delete safely stays
  report-only. ([#188](https://github.com/leancodepl/ciach/pull/188))
- `exported-packages` now reports the unused members of a type that other
  packages can't get an instance of. `--no-public` now keeps the members of a
  private type that a public declaration can return as `dynamic` or through a
  type parameter.
  ([#190](https://github.com/leancodepl/ciach/pull/190))

## 0.7.2

- Stop reporting the declarations in Pigeon input files that Pigeon generates
  code from. ([#183](https://github.com/leancodepl/ciach/pull/183))
- Fix reporting the later variables of a top-level statement such as
  `@pragma('vm:entry-point') int a = 0, b = 0;`. Before, only `a` was kept by
  the annotation, or by a `// ciach:ignore` above the statement, and `b` was
  reported as unused. ([#174](https://github.com/leancodepl/ciach/pull/174))
- Stop reporting Flutter widget previews: the declarations annotated with
  `@Preview` or `@MultiPreview`, or with a subtype of either, in a package
  that depends on `flutter`. ([#179](https://github.com/leancodepl/ciach/pull/179))
- Keep a Serverpod endpoint when `package:serverpod`'s `Endpoint` is among the
  supertypes of its class, also through another class. Before, ciach kept only
  a class whose `extends` clause named `Endpoint`, whichever package declared
  it. ([#176](https://github.com/leancodepl/ciach/pull/176))
- Fix what ciach keeps as entry points:
  - A class whose member has `@pragma('vm:entry-point')` is no longer
    reported, so `--remove` no longer deletes it.
  - `@pragma`, `@JSExport` and `@reflectiveTest` count only when the SDK,
    `package:js` or `package:test_reflective_loader` declares them, and
    `vm:entry-point` only as the argument of `@pragma`.
  - A class that extends Serverpod's `Endpoint` is kept also without public
    methods.
  ([#175](https://github.com/leancodepl/ciach/pull/175))
- Report unused typedefs under a new `typedef` kind, which `--kinds` accepts.
  Before, an unused `typedef A = B;` was never reported and kept `B` from
  being reported, and an unused function typedef was reported as a `class`.
  ([#167](https://github.com/leancodepl/ciach/pull/167))
- Skip the `.widget_preview` directory, in which `flutter widget-preview start`
  writes the app that shows the previews. Before, ciach scanned that app like
  the project's own code.
  ([#182](https://github.com/leancodepl/ciach/pull/182))

## 0.7.1

- Restructure the README.
  ([#162](https://github.com/leancodepl/ciach/pull/162))
- A generic class or mixin that only `with` or `implements` clauses name is now
  reported and removed like any other. A type named only in the type arguments
  of such a class or mixin in a clause, like `T` in `with M<T>`, is reported in
  the same run, except with `--no-transitive`. ([#153](https://github.com/leancodepl/ciach/pull/153))
- Report unused unnamed extensions and their members in an exported package
  and with `--no-public`, and label them `(private)`.
  ([#160](https://github.com/leancodepl/ciach/pull/160))
- Report unused `call` methods. Before, every `call` method was skipped,
  also one that nothing calls.
  ([#151](https://github.com/leancodepl/ciach/pull/151))
- With `exported-packages`, a member used in unused code and in live code is
  no longer reported as unused or listed under "Recovered references".
  ([#149](https://github.com/leancodepl/ciach/pull/149))
- Scans are faster: the check for uses that the reference search missed
  takes less time. On a large package, it went from about 110 to 30 seconds.
  ([#139](https://github.com/leancodepl/ciach/pull/139))
- `--remove` now lists the files that it deleted and the declarations that it
  left empty one per line. Before, it listed them on one line, separated by
  commas. ([#136](https://github.com/leancodepl/ciach/pull/136))
- `--help` and README.md no longer say that a declaration used only from files
  that `--exclude` skips is reported. The references in those files count, as
  they did before. ([#136](https://github.com/leancodepl/ciach/pull/136))

## 0.7.0

- **Breaking:** `--overrides`, `--operators`, `--report-tojson` and
  `--unused-union-members` are now one option, `--also`, and
  `--generated-suffix` is replaced by `--generated-glob`. `--fail-public` is
  gone. Using a removed option is an error that says what to use instead. See
  [MIGRATION.md](MIGRATION.md).
  ([#105](https://github.com/leancodepl/ciach/pull/105))
- **Breaking:** `--transitive` is now on by default: a helper called only by
  dead code, and a dead cycle, are reported in the same run instead of after
  a removal and a second run. See [MIGRATION.md](MIGRATION.md).
  ([#131](https://github.com/leancodepl/ciach/pull/131))
- With `--unused-translations`, ciach reports only the unused messages of the
  gen-l10n template file. Before, it also reported the code gen-l10n writes
  around them, such as the delegate class, and said to remove it from the ARB
  file. ([#134](https://github.com/leancodepl/ciach/pull/134))
- An unused mixin is reported as a `mixin`, not a `class`, and a member of a
  private class as private, not public.
  ([#134](https://github.com/leancodepl/ciach/pull/134))
- With `-v`, an error you can fix yourself, such as a package without
  `pub get`, no longer comes with a stack trace that reads like a crash.
  ([#134](https://github.com/leancodepl/ciach/pull/134))
- ciach no longer runs your lint rules and analyzer plugins, which it doesn't
  need. On a Flutter app with an analyzer plugin, a run now takes about a third
  less time and much less memory. Your files and what `dart analyze` reports
  stay the same. ([#132](https://github.com/leancodepl/ciach/pull/132))
- `--remove` now lists the `//` comments it leaves right above removed code,
  so you can check whether they still belong. It also deletes an `// ignore:`,
  `// expect_lint:` or `// cspell:disable-next-line` comment above or at the end
  of a removed declaration, which before stayed and applied to the next line.
  ([#129](https://github.com/leancodepl/ciach/pull/129))
- ciach now reports an unused class, mixin, extension, extension type or enum
  once, instead of also listing each of its members. The same goes for a class
  or mixin that only `with` or `implements` clauses use. A used enum whose
  values are all unused is reported once and left in place.
  ([#121](https://github.com/leancodepl/ciach/pull/121))
- ciach now reports a class or mixin whose members are all unused and that
  only `with` or `implements` clauses use, and `--remove` deletes it and
  removes it from those clauses. When other code still uses such a type,
  `--remove` keeps it empty and lists it in the summary; before, it left it
  empty without saying so.
  ([#118](https://github.com/leancodepl/ciach/pull/118))
- `--remove` no longer breaks a field or variable statement with a comment
  inside, such as `int a = 1, /* note */ b = 2;`. Before, it left `int ;`
  behind, or kept a declarator it couldn't cut without saying so.
  ([#128](https://github.com/leancodepl/ciach/pull/128))
- New `exported-packages` option: list the packages that code outside the
  analysis imports, such as one published to pub.dev, and ciach doesn't report
  what other packages can import from them. `--exported` is gone.
  ([#105](https://github.com/leancodepl/ciach/pull/105))
- Unused translations are reported by default when an `l10n.yaml` is present.
  ([#105](https://github.com/leancodepl/ciach/pull/105))
- An analyzer plugin that `analysis_options.yaml` loads by path, and the files
  that `flutterfire configure` writes, are no longer reported as unused.
  ([#105](https://github.com/leancodepl/ciach/pull/105))
- With `-v`, ciach suggests an `--analysis-root` when another package in the
  repository uses the scanned one through a `path:` dependency.
  ([#105](https://github.com/leancodepl/ciach/pull/105))
- `--help` lists the options in groups.
  ([#105](https://github.com/leancodepl/ciach/pull/105))
- If a class, enum, mixin or extension type is mentioned only in doc comments
  and has unused members, ciach now reports the type once, and `--remove`
  leaves it alone. Before, ciach reported each unused member, and `--remove`
  deleted them and left an empty type.
  ([#116](https://github.com/leancodepl/ciach/pull/116))
- In `entry-points`, you now write a constructor the way the report shows it:
  `MyWidget.new` or `MyWidget.named`. Before, `MyWidget.new` matched nothing
  and named constructors could not be listed at all. `MyWidget.MyWidget` is
  now an error.
  ([#117](https://github.com/leancodepl/ciach/pull/117))
- An `entry-points` rule for a class or extension type now also keeps its
  unnamed constructor. Before, ciach still reported that constructor as
  unused. Named constructors and other members are still checked.
  ([#115](https://github.com/leancodepl/ciach/pull/115))
- Add `// ciach:ignore` comments that keep code from being reported or
  removed. Put one above a declaration or at the end of its line, put
  `// ciach:ignore-start` and `// ciach:ignore-end` around a range, or keep a
  whole file with `// ciach:ignore-file`.
  ([#104](https://github.com/leancodepl/ciach/pull/104))
- If a scanned package hasn't had `dart pub get`, ciach now stops with exit
  code 2 and lists that package. Before, it reported code used by that package
  as unused.
  ([#120](https://github.com/leancodepl/ciach/pull/120))
- Stop reporting test calls as declarations. `test(...)`, `group(...)` and
  calls to `@isTest` functions such as `testWidgets` were listed as unused
  or doc-only, and `--remove` could delete them.
  ([#119](https://github.com/leancodepl/ciach/pull/119))
- Add `--format` values `azure` and `teamcity`, the default on their service
  as `github` is on GitHub Actions, and `sarif`, `checkstyle` and `gitlab`
  (Code Quality) reports for other tools to import.
  ([#103](https://github.com/leancodepl/ciach/pull/103))
- On GitHub Actions, GitLab CI and Azure Pipelines, report paths start at the
  repository root wherever ciach runs from, not only when it runs there.
  ([#103](https://github.com/leancodepl/ciach/pull/103))
- On CI, detected from the environment, `--set-exit-if-changed` and
  `--verbose` default to on, progress to off, and on GitHub Actions `--format`
  to `github`; `--[no-]ci` overrides the detection.
  ([#101](https://github.com/leancodepl/ciach/pull/101))
- Report files with nothing but comments and `library`, `import` or
  `part of` directives, in an "Empty files" section. They count toward
  `--set-exit-if-changed`, and `--remove` deletes them with the directives
  naming them. An empty conditional-import variant is reported for removal by
  hand.
  ([#100](https://github.com/leancodepl/ciach/pull/100))
- `--transitive` also reports dead cycles: declarations that only reference
  each other.
  ([#87](https://github.com/leancodepl/ciach/pull/87))
- A dead `StatefulWidget` whose `State` is used elsewhere (say, by a
  `GlobalKey`) is report-only: `--remove` deleted the widget and left
  `State<Widget>` naming a missing type. A `State` in another file is now
  removed with its widget, instead of being left behind the same way.
  ([#87](https://github.com/leancodepl/ciach/pull/87))
- Add `--no-exported` (`exported: false`): skip only declarations other
  packages can import. ([#85](https://github.com/leancodepl/ciach/pull/85))
- Resolve `package:` URIs through `.dart_tool/package_config.json`, as Dart
  does, instead of the pubspecs under the root. `--remove` no longer keeps an
  emptied file because a path dependency outside the root has a file at the
  same `lib/` path. ([#92](https://github.com/leancodepl/ciach/pull/92))
- Skip entry points and generated files without any configuration:
  - Entry points: builder factories, Flutter plugin classes, dart_frog
    handlers, Serverpod endpoints, analyzer and custom_lint plugins, and
    `@JSExport` and `@reflectiveTest` members.
  - Generated files: build_runner and gen-l10n output, and more kinds of
    generated-code banners (protoc, Pigeon, …).
  - New flags: `--no-project-config` and `--unused-translations`.
  ([#86](https://github.com/leancodepl/ciach/pull/86))
- A top-level getter named only in a `show` or `hide` combinator is no longer
  reported, so `--remove` no longer leaves the combinator naming nothing.
  ([#93](https://github.com/leancodepl/ciach/pull/93))
- Namesakes in the variants of a conditional import are checked together.
  Before, everything outside the default variant was reported, and `--remove`
  broke the build on the other platforms.
  ([#94](https://github.com/leancodepl/ciach/pull/94))

## 0.6.0

- **Breaking:** `FinderOptions.onProgress` is removed; ciach logs through
  `package:logging`.
  ([#78](https://github.com/leancodepl/ciach/pull/78))
- Recommend `dart install ciach` over `dart pub global activate` in the README
  and on the website. ([#83](https://github.com/leancodepl/ciach/pull/83))
- A failed analysis server request no longer stops the run: the affected code
  is kept and listed under "Not analyzed". The result goes to stdout, the log
  to stderr, with more color.
  ([#78](https://github.com/leancodepl/ciach/pull/78))
- Require `glob` 2.2.0. On 2.1.x, `**/flutter_test_config.dart` did not match
  a `flutter_test_config.dart` at the package root, so its `testExecutable`
  was reported as unused.
  ([#75](https://github.com/leancodepl/ciach/pull/75))
- Add `--generated-glob <glob>` (and `generated-glob:` in `ciach.yaml`): treat
  matching files as generated, so their references count but nothing in them
  is reported or removed. For output a suffix can't pick out, like
  `flutter gen-l10n`'s `lib/l10n/**`, which has neither a suffix nor the
  banner. Unlike `--exclude`, the files are still opened.
  ([#76](https://github.com/leancodepl/ciach/pull/76))
- A member used only through an override, from a file that doesn't import the
  member's library, is no longer reported (nor deleted with `--remove`).
  ([#79](https://github.com/leancodepl/ciach/pull/79))
- Checking a dead member's overrides is much faster: they share its
  references, so they are no longer queried one by one.
  ([#77](https://github.com/leancodepl/ciach/pull/77))
- Add `--transitive` (and `transitive:` in `ciach.yaml`): also report
  declarations referenced only from other findings, which used to take another
  run after `--remove`. Each one names the findings that reference it
  (`onlyReferencedFrom` in `-f json`). Off by default.
  ([#72](https://github.com/leancodepl/ciach/pull/72))
- A reference from inside a declaration's own span no longer keeps it alive,
  for every kind: a function or method called only by itself is now reported.
  Classes already worked this way.
  ([#67](https://github.com/leancodepl/ciach/pull/67))
- `FinderOptions` normalizes `rootPath` and `analysisRootPath`, and a run throws
  an `ArgumentError` when the analysis root doesn't contain the scanned one, so
  a library caller gets the check the CLI already had. The constructor is no
  longer `const`.
  ([#64](https://github.com/leancodepl/ciach/pull/64))
- `--remove` deletes a dead member's overrides along with it, so no `@override`
  is left overriding nothing. A member is reported but not removed when one of
  its overrides can't be deleted: a declaring parameter of a primary
  constructor, or one in a file the run didn't scan.
  ([#63](https://github.com/leancodepl/ciach/pull/63))
- Read a field declarator's doc comment and annotations from the statement it
  belongs to. `b` in `@override final int a, b;` reported none of its own, so
  it was checked where an `@override` member is skipped.
  ([#63](https://github.com/leancodepl/ciach/pull/63))
- Add `--analysis-root <path>` (and `analysis-root:` in `ciach.yaml`): count
  references from a directory wider than the scanned package, so a sibling
  package that depends on it by `path:` keeps what it calls alive. What is
  scanned, reported and removed is unchanged. A pub workspace needs no setting.
  ([#61](https://github.com/leancodepl/ciach/pull/61))

## 0.5.0

- Read declarations from the analysis server's outline instead of the source
  text. `--remove` deletes a declaration's doc comment and annotations as the
  analyzer delimits them: a multi-line annotation goes with it, a `//` comment
  above it stays. `UnusedDeclaration` gains `fullRange`.
  ([#53](https://github.com/leancodepl/ciach/pull/53))
- Read comments and annotations from the analysis server's semantic tokens.
  Dartdoc links in `/** */` comments count as doc-only references, and
  `@override` and `vm:entry-point` are detected by annotation, not by text.
  ([#54](https://github.com/leancodepl/ciach/pull/54))
- Read the syntax around a reference from the analysis server's selection
  ranges instead of a built-in lexer.
  ([#55](https://github.com/leancodepl/ciach/pull/55))
- Ask the analysis server about a class's superclass before blocking the
  removal of its last constructor: a `StatelessWidget` subclass is no longer
  blocked on `super.key`. The built-in Dart lexer is gone.
  ([#56](https://github.com/leancodepl/ciach/pull/56))

## 0.4.5

- Stop reporting (and removing) `testExecutable` in a `flutter_test_config.dart`,
  which only the `flutter test` bootstrap calls.
  ([#51](https://github.com/leancodepl/ciach/pull/51))
- Add `entry-points` to `ciach.yaml`: `{name, glob}` rules for a project's own
  tool-called declarations. A member rule keeps its type; `--verbose` names each
  skipped entry point.
- Check `extension`s and `extension type`s, which were invisible before: a dead
  one is removed whole rather than having its members stripped and the shell
  left behind. `-k extension` and `-k extension-type` select them, and members
  report as `Extension.member`.
  ([#50](https://github.com/leancodepl/ciach/pull/50))
- `--remove` deletes a file it leaves with only `library`/`import`/`part of`
  lines and drops the directives naming it; `removeDeclarations` returns a
  `RemovalResult`. ([#50](https://github.com/leancodepl/ciach/pull/50))

## 0.4.4

- Fix a compiled `ciach` (`dart install`) spawning itself as the analysis
  server and failing every run. ([#44](https://github.com/leancodepl/ciach/pull/44))
- Show the analysis server's exit code and stderr when it dies.

## 0.4.3

- Add `--version`, and show the version in the `--help` header. The analysis
  server now sees the real version instead of `1.0.0`.

## 0.4.2

- Support Dart 3.13 primary constructors: a dead constructor or declaring
  parameter in a class header is report-only, since `--remove` cannot delete
  part of a header.
- Stop reporting a primary constructor's `this : …` body part as a `Class.this`
  finding, and a dead class's declaring parameters separately from the class.
- Count only what `--remove` actually deletes in its summary.

## 0.4.1

- Fix a constructor reached only through a dot shorthand (`.new(…)`), from a
  file that never names its class, being reported as unused.

## 0.4.0

- Add config file support: any option can be set in a `ciach.yaml` in the
  package root, and the command line overrides it. `--config <path>` reads one
  from elsewhere, `--no-config` ignores it.
- Add `-v`, `--verbose` to narrate a run on stderr: config used, every setting
  and the layer it came from, scan phases, what `--remove` touches. Supersedes
  `--progress`.
- Fix a comment mentioning `@override` or `vm:entry-point` skipping the declaration below it. ([#29](https://github.com/leancodepl/ciach/pull/29))
- Add a secondary `textDocument/definition` check for zero-reference
  declarations, so valid uses the reference search misses no longer produce
  false 'unused' reports. ([#26](https://github.com/leancodepl/ciach/pull/26))
- Add `--[no-]fail-public` (default on): `--no-fail-public` still reports unused
  public declarations but excludes them from `--set-exit-if-changed`, so CI fails
  only on unused private ones. ([#23](https://github.com/leancodepl/ciach/pull/23))
- Document the `--unused-union-members`, `--report-tojson`,
  `--generated-suffix`, and `--help` options in the README, which existed in
  the CLI but were missing from the options table.
  ([#22](https://github.com/leancodepl/ciach/pull/22))

## 0.3.0

- Lower the minimum Dart SDK constraint from `^3.12.2` to `^3.10.0`.
  ([#20](https://github.com/leancodepl/ciach/pull/20))
- Never report a `toJson()` as unused; `jsonEncode(obj)` calls it by dynamic
  dispatch, with no source-level reference for the search to see. Opt back in
  with `--report-tojson`. ([#17](https://github.com/leancodepl/ciach/pull/17))
- Add `--generated-suffix` (repeatable) to treat extra filename suffixes as
  generated, on top of the built-in set (`*.g.dart`, `*.freezed.dart`, …).
  ([#13](https://github.com/leancodepl/ciach/pull/13))
- Open generated files during analysis so a declaration referenced only from
  generated code is no longer misreported as unused.
  ([#13](https://github.com/leancodepl/ciach/pull/13))
- Fix `--remove` corrupting compact single-line enums (`enum E { a, b, c }`)
  when removing one or more values.
  ([#11](https://github.com/leancodepl/ciach/pull/11))
- Fix `--remove` deleting the leading doc/annotation comment and header when
  removing a value from a compact single-line enum.
  ([#11](https://github.com/leancodepl/ciach/pull/11))
- Report a whole dead class as unused, not just its constructor, so `--remove`
  deletes the class instead of stranding it. Detection is conservative: any
  reference from outside the class keeps it alive.
  ([#10](https://github.com/leancodepl/ciach/pull/10))
- Remove a dead `StatefulWidget` together with its paired private `State`
  subclass, so `State<DeletedWidget>` never dangles.
  ([#10](https://github.com/leancodepl/ciach/pull/10))
- Add remove-safety guards: `--remove` skips (but still reports) any removal
  that wouldn't compile — emptying a still-referenced enum, dropping a sole
  constructor with `final` fields, or dropping a super-forwarding constructor.
  ([#10](https://github.com/leancodepl/ciach/pull/10))
- Add opt-in `--unused-union-members` to report sealed types that are only
  pattern-matched and never constructed. Report-only: `--remove` never deletes
  them. ([#10](https://github.com/leancodepl/ciach/pull/10))
- Skip `call` methods by default; implicit-call references (`obj(...)`) aren't
  resolvable, so they were always misreported as unused.
  ([#14](https://github.com/leancodepl/ciach/pull/14))
- Report an unused private constructor like any other dead declaration (and
  remove it with `--remove`); a sole zero-parameter `ClassName._()` also gets a
  hint suggesting `abstract final class` to keep a static-only class
  non-instantiable. ([#14](https://github.com/leancodepl/ciach/pull/14))
- Fix enum values reached only through `.values` iteration being reported as
  unused. ([#15](https://github.com/leancodepl/ciach/pull/15))
- Fix unused enum values being reported under the `enum` kind instead of
  `enum-value`. ([#12](https://github.com/leancodepl/ciach/pull/12))
- Don't report deserialized freezed union variants as unused; the generated
  `fromJson` builds the concrete subclass directly, bypassing the redirecting
  factory. ([#16](https://github.com/leancodepl/ciach/pull/16))

## 0.2.0+2

- Update the README. ([#6](https://github.com/leancodepl/ciach/pull/6))

## 0.2.0+1

- Add pub.dev `topics` and `issue_tracker` metadata for discoverability. No
  code changes. ([#5](https://github.com/leancodepl/ciach/pull/5))

## 0.2.0

- Add `--remove` to delete unused declarations from source after reporting
  them, with a confirmation prompt; `--remove --force` skips the prompt.
  ([#4](https://github.com/leancodepl/ciach/pull/4))
- Skip operator overloads (`operator +`, `operator ==`, …) by default — the
  analysis server can't resolve infix operator syntax back to the
  declaration, so a used operator was always reported as unused. Pass
  `--operators` to include them anyway.
  ([#4](https://github.com/leancodepl/ciach/pull/4))
- Report declarations referenced only from a dartdoc `[Xxx]` comment link as
  a separate, informational "doc-only" category (in `text`, `json`, and
  `github` output) instead of hiding them entirely. Doc-only findings are
  never deleted by `--remove`.
  ([#4](https://github.com/leancodepl/ciach/pull/4))
- Clarify installation instructions: global activation vs. adding `ciach` as
  a dev dependency. ([#4](https://github.com/leancodepl/ciach/pull/4))

## 0.1.0

Initial implementation. ([#1](https://github.com/leancodepl/ciach/pull/1))
