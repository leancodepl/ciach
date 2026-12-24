# ciach.leancode.co

The [ciach](https://pub.dev/packages/ciach) landing page, a static
[Jaspr](https://jaspr.site) site. It uses Jaspr from the commit on the `next`
branch that `dependency_overrides` in `pubspec.yaml` names. Activate the Jaspr
CLI from the same commit with the `dart pub global activate` command in
`tool/netlify_build.sh`, then run:

```bash
dart pub get
jaspr serve
```

`bash tool/build.sh` builds it into `build/jaspr`. Netlify builds the site
through its GitHub App with `tool/netlify_build.sh`, which installs Dart and
the Jaspr CLI and runs the same script: a Deploy Preview for each pull
request, and production on every push to `main`.

`dart run tool/generate_assets.dart` writes the icons, the social card and the
web manifest to `web/`. Run it after a change to the code that they are made
from, such as the palette, `Icon.ciach`, `OgCard` or `webManifest`, and commit
the result. `dart test` compares the committed files with what the script would
write, and CI runs it on every pull request that changes the site. Colors live
in `lib/palette.dart`.

Each component's class names are scoped to it with
[jaspr_class_scope](https://pub.dev/packages/jaspr_class_scope): a component
declares them as `_class('name')` and renders them with a suffix of its own.
The `.scopes.dart` part files holding those suffixes are generated and
committed; `jaspr serve` and `jaspr build` rewrite them, and so does
`dart run build_runner build`, after a component is added, renamed or moved.
