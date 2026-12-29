{{!
  AI-Provenance:
    model: claude-fable-5-1
    harness: Claude Code
    plugins:
      - lean-ai-provenance
    skills:
      - mark-ai-provenance
}}

## What it skips by default

Each of these is a known source of false positives. Where there is a flag, it opts back in at that cost.

| Skipped | Why | Flag |
| --- | --- | --- |
| `main` | the entry point is never unused | — |
| `testExecutable` in a `flutter_test_config.dart` | `flutter test` calls it | — |
| Entry points from the project config | a framework or a tool calls them | `--no-project-config` |
| `@override` members | often reached polymorphically or by a framework (`build`, `initState`, `==`, …), which a name-based search misses. One that overrides a dead member is dead too, and `--remove` takes both | `--also overrides` |
| Operators that override one from the SDK or another package, such as `==` | the SDK calls `==` with no code that names it, and the uses through the other package's type can't be found | — |
| Members that a subclass inherits as the implementation of a member that ciach doesn't check, such as `message` in `class E extends Base implements FormatException` | the subclass needs them to implement that member | — |
| Declarations and files marked `// ciach:ignore` | they are kept on purpose | — |
| `@pragma('vm:entry-point')`, and the class of a member that has it | reachable from native code or reflection | — |
| `@JSExport`, and the public members of a `@JSExport` class | JavaScript can call them | — |
| `test_…` methods of a `@reflectiveTest` class | they run through `dart:mirrors` | — |
| The fields of an FFI `Struct` or `Union` | native code uses them, and removing one changes the memory layout. An unused struct is still removed as a whole | — |
| Generated files | by filename, by a generated-code banner, by the project config and by `--generated-glob`. Still read, so a declaration used only from a `.g.dart` is not misreported | `--generated` |
| Directories whose name starts with a dot, such as `.github` | `dart analyze` skips them too. Uses in them still count, except in `.dart_tool`, `.fvm`, `.git`, `.widget_preview` and git worktrees, such as those of Claude Code. To scan such a directory, pass its path or name it in `--include`, as in `.github/**` | — |
| `build` and `node_modules` directories | tools write them | — |
| `toJson()` | `jsonEncode(obj)` calls it by dynamic dispatch, leaving no reference | `--also tojson` |
| Type parameters | always used within their scope | — |
| dartdoc `[Xxx]` links | not a code reference; reported as doc-only instead | — |

The three annotations count only when they come from their own libraries: `pragma` from `dart:core`, `JSExport` from `dart:js_interop` or `package:js`, and `reflectiveTest` from `package:test_reflective_loader`. A class or constant of the same name from another package keeps nothing.

The variants of a conditional import, like `io.dart` and `web.dart` in `import 'io.dart' if (dart.library.js_interop) 'web.dart';`, are checked together: a public declaration shares the references of its namesakes in the other variants, and is reported and removed only with them. A variant whose other variant is not scanned is not checked.

Private constructors are not skipped: an unused `ClassName._` is dead code like any other. A sole `ClassName._()` with no parameters, the classic prevent-instantiation marker, comes with a hint suggesting `abstract final class` instead.

### Entry points

Some declarations are only called from code a tool generates, so nothing in the package references them: `flutter test` runs `testExecutable`, flutter_tools calls `MyPlugin.registerWith()`. ciach knows about `main` and `testExecutable`, and reads these from the project's own files:

| Source | Entry point |
| --- | --- |
| `build.yaml` builders | the functions under `builder_factories` or `builder_factory` |
| `pubspec.yaml` plugin | `registerWith` on each platform's `dartPluginClass` and on the web `pluginClass` |
| `flutter` | the declarations annotated with Flutter's `@Preview` or `@MultiPreview`, with a subtype of either or with a constant that holds one, which `flutter widget-preview` shows |
| `dart_frog` | `onRequest`, `middleware`, `init`, `run` |
| `serverpod` | the classes that have Serverpod's `Endpoint` among their supertypes, and their public methods |
| `analysis_server_plugin`, or a package an `analysis_options.yaml` under the root loads as a plugin by `path:` | `plugin` in `lib/main.dart` |
| `custom_lint_builder` | `createPlugin` in `lib/<package>.dart` |
| `pigeon` | in each file that imports `package:pigeon/pigeon.dart`, the declarations that Pigeon generates code from: classes, enums, `const` top-level variables and the declaration with `@ConfigurePigeon`. An abstract class counts only with an API annotation such as `@HostApi` |

List any other entry points under `entry-points:` in `ciach.yaml`:

```yaml title="ciach.yaml"
entry-points:
  - name: MyHost.callback         # a member: `Type.member`, no type parameters
    glob: 'lib/my_host.dart'      # one glob or a list; omit for any file
  - name: bootstrap               # a top-level declaration
    glob: 'lib/src/isolate.dart'
  - annotation: Story             # declarations annotated with `Story`
    package: stories              # the package that declares `Story`
```

A matching declaration is neither reported nor removed:

- A `name` rule for a member also keeps its type. The type's other members are still checked.
- A `name` rule for a class or extension type also keeps its unnamed constructor, but not its named ones. Name a constructor the way the report does: `MyWidget.new` or `MyWidget.named`.
- An `annotation` rule keeps the declarations annotated with the class from `package`, also through a typedef, a subtype such as `@DarkStory()`, or a constant such as `@story` for `const story = Story();`.

`-v` names each skipped entry point.

### Ignore markers

A `// ciach:ignore` comment keeps a declaration from being reported or removed:

```dart copy=false
// ciach:ignore
void keptForTheWidgetbook() {}        // the declaration on the next line

/// Its doc comment and annotations may sit around the marker.
// ciach:ignore
@visibleForTesting
void alsoKept() {}

void keptToo() {} // ciach:ignore    // after code: the one named on its line

int length(
  String text,
  // ciach:ignore
  bool keptParameter,                 // only this parameter
) => text.length;

// ciach:ignore-start
class Catalog {                       // everything named in the range
  void member() {}
}
// ciach:ignore-end
```

`// ciach:ignore-file` anywhere in a file keeps the whole file: ciach still counts the uses of other code in it, but reports and changes nothing in it.

Any declaration can be marked, enum values, constructors and parameters included. Marking a member also keeps its type, while the type's other members are still checked. Marking a parameter doesn't keep its function: when nothing uses the function, ciach still reports it. A marker at `this.x` doesn't keep the field `x`: mark the field itself. Free text may follow a marker, as a reason. Only `//` comments count: a marker in a doc comment, a block comment or a string does nothing. ciach warns about a marker that keeps nothing, an unclosed range, and an unknown `// ciach:` word, and `-v` names each kept declaration.

### Generated files

Besides files named like generated code or carrying a generated-code banner, ciach treats these as generated:

- The files build_runner writes into the source tree, as `build.yaml` configures them.
- The files `flutter gen-l10n` writes, as `l10n.yaml` configures them. The template file is scanned instead, and its unused messages reported; `--no-unused-translations` treats it as generated too.
- The `firebase_options*.dart` files `flutterfire configure` writes, as `firebase.json` records them.

ciach also scans the `assets.gen.dart` file that [FlutterGen](https://github.com/FlutterGen/flutter_gen) writes, and reports the assets that nothing uses. An asset counts as used in these cases:

- Code uses its getter, or the `values` list or the `path` of its directory.
- Its file name is in a string in Dart code, in a YAML file at the root of the package, such as `flutter_launcher_icons.yaml`, or in another asset, such as a JSON file.
- A string in Dart code or in such a YAML file has the start of its path, such as `'assets/flags/$code.png'` for each file in `assets/flags`. The string can leave out the first directories, as in `'flags/$code.png'`.

ciach doesn't report images in a directory such as `2.0x`, or the assets of a package that `--exported-packages` matches. When you delete an asset, delete its variants and its own entry in `pubspec.yaml` too, and run FlutterGen again. To treat `assets.gen.dart` as generated, list it under `generated-glob`.

Every package under the scanned path is read from its own files, so scanning the root of a pub workspace or monorepo covers all of its members. When you scan a directory in a package, as in `ciach lib`, ciach reads the files of that package.
