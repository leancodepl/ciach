import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/project_config/build_extensions.dart';
import 'package:ciach/src/project_config/project_config.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/temp_dir.dart';
import '../support/unlistable.dart';

void main() {
  late Directory tempDir;

  setUp(() => tempDir = createTempDir());

  void write(String path, String content) => tempDir.write(path, content);

  /// Returns the config that applies to a scan of [scanned], a directory of the
  /// package.
  ProjectConfig read({String scanned = '.'}) =>
      .read(tempDir.path, scannedPath: p.join(tempDir.path, scanned));

  test('a file that does not parse is ignored', () {
    write('pubspec.yaml', 'name: [unclosed');
    write('build.yaml', '- a list');

    check(read())
      ..rules.isEmpty
      ..generatedGlobs.isEmpty;
  });

  test('plugin classes: dartPluginClass, and pluginClass on web only', () {
    write('pubspec.yaml', '''
name: my_plugin
flutter:
  plugin:
    platforms:
      android: {pluginClass: MyPluginJava}
      linux: {dartPluginClass: MyPluginLinux, dartFileName: src/linux.dart}
      windows: {dartPluginClass: MyPluginWindows, pluginClass: MyPluginCpp}
      web: {pluginClass: MyPluginWeb, fileName: my_plugin_web.dart}
''');

    check(read()).rules.deepEquals({
      'MyPluginLinux.registerWith in lib/src/linux.dart',
      'MyPluginWindows.registerWith in lib/**',
      'MyPluginWeb.registerWith in lib/my_plugin_web.dart',
    });
  });

  test('frameworks and plugins, by dependency', () {
    write('pubspec.yaml', '''
name: my_lints
dependencies: {dart_frog: any, analysis_server_plugin: any, flutter: {sdk: flutter}}
dev_dependencies: {serverpod: any, custom_lint_builder: any}
''');

    check(read()).rules.deepEquals({
      'onRequest in routes/**',
      'middleware in routes/**_middleware.dart',
      'init in main.dart',
      'run in main.dart',
      'public methods of `Endpoint` subtypes',
      'plugin in lib/main.dart',
      'createPlugin in lib/my_lints.dart',
      'declarations annotated with `@Preview` from `package:flutter` or a subtype of it',
      'declarations annotated with `@MultiPreview` from `package:flutter` or a subtype of it',
    });
  });

  group('build.yaml', () {
    test('builder factories imported from this package are entry points', () {
      write('pubspec.yaml', 'name: my_gen');
      write('build.yaml', '''
builders:
  my_builder:
    import: package:my_gen/builder.dart
    builder_factories: [myBuilder, otherBuilder]
    build_extensions: {.dart: [.my.dart]}
    auto_apply: root_package
    build_to: source
  foreign: {import: package:other/builder.dart, builder_factories: [foreign]}
post_process_builders:
  cleanup: {import: package:my_gen/src/cleanup.dart, builder_factory: cleanup}
''');

      check(read())
        ..rules.deepEquals({
          'myBuilder in lib/builder.dart',
          'otherBuilder in lib/builder.dart',
          'cleanup in lib/src/cleanup.dart',
        })
        ..generatedGlobs.deepEquals(['**.my.dart']);
    });

    test('build_extensions become globs, as package:build expands them', () {
      check(
        outputGlobs({
          '.dart': ['.g.dart', '.g.part', '.dart'],
          '^lib/config.yaml': 'lib/config.dart',
          r'$lib$': ['all.dart'],
          r'$package$': ['tool/all.dart'],
          '^lib/{{}}.dart': 'lib/generated/{{}}.g.dart',
          '{{dir}}/{{file}}.dart': ['{{dir}}/gen/{{file}}.x.dart'],
          'assets/{{}}.json': 'lib/assets/{{}}.dart',
        }).toList(),
      ).deepEquals([
        '**.g.dart',
        'lib/config.dart',
        'lib/all.dart',
        'tool/all.dart',
        'lib/generated/**.g.dart',
        '**/gen/**.x.dart',
        '**lib/assets/**.dart',
      ]);
    });

    group('the builders applied to this package', () {
      setUp(() {
        write('.dart_tool/package_config.json', '''
{"configVersion": 2, "packages": [
  {"name": "app", "rootUri": "../", "packageUri": "lib/"},
  {"name": "gen", "rootUri": "../deps/gen", "packageUri": "lib/"},
  {"name": "missing", "rootUri": "../deps/missing", "packageUri": "lib/"}
]}
''');
        write('pubspec.yaml', 'name: app\ndev_dependencies: {gen: any}\n');
        write('deps/gen/build.yaml', '''
builders:
  dependents: {auto_apply: dependents, build_to: source, build_extensions: {.dart: [.dependents.dart]}}
  everywhere: {auto_apply: all_packages, build_to: source, build_extensions: {.dart: [.everywhere.dart]}}
  to_cache: {auto_apply: dependents, applies_builders: [gen|combining], build_extensions: {.dart: [.cache.dart]}}
  combining: {build_to: source, build_extensions: {.dart: [.combined.dart]}}
  own_tests_only: {auto_apply: root_package, build_to: source, build_extensions: {.dart: [.internal.dart]}}
  opt_in: {build_to: source, build_extensions: {.dart: [.opt_in.dart]}}
  gen: {build_to: source, build_extensions: {.dart: [.gen.x.dart]}}
''');
      });

      test('by auto_apply, and the builders they apply', () {
        check(read())
          ..generatedGlobs.unorderedEquals([
            '**.dependents.dart',
            '**.everywhere.dart',
            '**.combined.dart',
          ])
          ..rules.isEmpty;
      });

      test('none by auto_apply when the targets opt out', () {
        write('build.yaml', r'''
targets:
  $default:
    auto_apply_builders: false
    builders:
      gen|opt_in:
''');

        check(read()).generatedGlobs.deepEquals(['**.opt_in.dart']);
      });

      test('dependents only for a direct dependency', () {
        write('pubspec.yaml', 'name: app\ndependencies: {other: any}\n');

        check(read()).generatedGlobs.deepEquals(['**.everywhere.dart']);
      });

      test('or as its targets enable and disable them', () {
        write('build.yaml', r'''
targets:
  $default:
    builders:
      gen|opt_in:
        enabled: true
      gen:
        generate_for: [lib/**]
      gen:dependents:
        enabled: false
''');

        check(read()).generatedGlobs.unorderedEquals([
          '**.everywhere.dart',
          '**.combined.dart',
          '**.opt_in.dart',
          '**.gen.x.dart',
        ]);
      });
    });

    test('build_extensions given as an option relocate the output', () {
      write('build.yaml', r'''
targets:
  $default:
    builders:
      source_gen|combining_builder:
        options:
          build_extensions:
            '^lib/{{}}.dart': 'lib/generated/{{}}.g.dart'
''');

      check(read()).generatedGlobs.deepEquals(['lib/generated/**.g.dart']);
    });
  });

  group('l10n.yaml', () {
    test('the output file and one per locale, in output-dir', () {
      write('l10n.yaml', '''
arb-dir: lib/l10n
output-dir: lib/src/gen/
output-localization-file: l10n.dart
template-arb-file: app_pl.arb
''');

      check(read())
        ..generatedGlobs.deepEquals([
          'lib/src/gen/l10n_*.dart',
          'lib/src/gen/l10n.dart',
        ])
        ..translations.deepEquals([
          (dartFile: 'lib/src/gen/l10n.dart', arbFile: 'lib/l10n/app_pl.arb'),
        ])
        ..has(
          'generatedGlobsExceptTranslations',
          (p) => p.generatedGlobsExceptTranslations,
        ).deepEquals(['lib/src/gen/l10n_*.dart']);
    });

    test('defaults to app_localizations.dart in the arb-dir', () {
      write('l10n.yaml', 'arb-dir: lib/i18n\n');
      check(read()).translations.deepEquals([
        (
          dartFile: 'lib/i18n/app_localizations.dart',
          arbFile: 'lib/i18n/app_en.arb',
        ),
      ]);
    });

    test('a synthetic package writes nothing to the source tree', () {
      write('l10n.yaml', 'synthetic-package: true\n');
      check(read()).generatedGlobs.isEmpty;
    });
  });

  test('the asset files that FlutterGen generated, wherever they are', () {
    const banner = '///  FlutterGen\n';
    write('pubspec.yaml', 'name: app\n');
    write('lib/src/generated/assets.gen.dart', banner);
    write('lib/gen/colors.gen.dart', banner);
    write('lib/other/assets.gen.dart', '// GENERATED CODE\n');
    write('pkgs/ui/pubspec.yaml', 'name: ui\n');
    write('pkgs/ui/lib/gen/assets.gen.dart', banner);

    check(read()).has('flutterGenFiles', (c) => c.flutterGenFiles).deepEquals([
      'lib/src/generated/assets.gen.dart',
      'pkgs/ui/lib/gen/assets.gen.dart',
    ]);
  });

  test("nested packages' config, scoped to their directory", () {
    write('pubspec.yaml', 'name: ws\nworkspace: [pkgs/app, pkgs/plugin]\n');
    write('pkgs/app/pubspec.yaml', 'name: app\ndependencies: {serverpod: any}');
    write('pkgs/app/l10n.yaml', 'output-localization-file: strings.dart\n');
    write('pkgs/plugin/pubspec.yaml', '''
name: plugin
flutter: {plugin: {platforms: {linux: {dartPluginClass: LinuxPlugin}}}}
''');
    write(
      'build/pubspec.yaml',
      'name: skipped\ndependencies: {dart_frog: any}',
    );

    check(read())
      ..rules.deepEquals({
        'public methods of `Endpoint` subtypes in pkgs/app/**',
        'LinuxPlugin.registerWith in pkgs/plugin/lib/**',
      })
      ..generatedGlobs.deepEquals([
        'pkgs/app/lib/l10n/strings_*.dart',
        'pkgs/app/lib/l10n/strings.dart',
      ])
      ..has(
        'translations.single.arbFile',
        (p) => p.translations.single.arbFile,
      ).equals('pkgs/app/lib/l10n/app_en.arb');
  });

  test('a package analysis_options.yaml loads by path is a plugin', () {
    write('pubspec.yaml', 'name: ws\nworkspace: [app, packages/app_lint]\n');
    write('analysis_options.yaml', '''
plugins:
  app_lint:
    path: packages/app_lint
  published_lint: ^1.0.0
''');
    write('app/pubspec.yaml', 'name: app');
    // It reaches analysis_server_plugin only through another package.
    write('packages/app_lint/pubspec.yaml', '''
name: app_lint
dependencies: {leancode_lint: any}
''');

    check(
      read(),
    ).rules.deepEquals({'plugin in packages/app_lint/lib/main.dart'});
  });

  test('the Dart files flutterfire configure wrote, from firebase.json', () {
    write('pubspec.yaml', 'name: ws\nworkspace: [app]\n');
    write('app/pubspec.yaml', 'name: app');
    write('app/firebase.json', '''
{
  "flutter": {
    "platforms": {
      "android": {"default": {"fileOutput": "android/app/google-services.json"}},
      "dart": {
        "lib/firebase_options_dev.dart": {"projectId": "dev"},
        "lib/firebase_options_prod.dart": {"projectId": "prod"}
      }
    }
  }
}
''');

    check(read()).generatedGlobs.deepEquals([
      'app/lib/firebase_options_dev.dart',
      'app/lib/firebase_options_prod.dart',
    ]);
  });

  test('a firebase.json that does not parse is ignored', () {
    write('pubspec.yaml', 'name: app');
    write('firebase.json', '{"flutter": ');

    check(read()).generatedGlobs.isEmpty;
  });

  test('every build.<name>.yaml counts, as build_runner --config picks it', () {
    write('pubspec.yaml', 'name: app');
    write('build.release.yaml', r'''
targets:
  $default:
    builders:
      source_gen|combining_builder:
        options:
          build_extensions: {'^lib/{{}}.dart': 'lib/gen/{{}}.g.dart'}
''');
    write('build.yaml', '''
builders:
  stamp: {import: package:app/builder.dart, builder_factories: [stamp]}
''');
    write('build.release.yaml.bak', 'not: [a config');

    check(read())
      ..generatedGlobs.deepEquals(['lib/gen/**.g.dart'])
      ..rules.deepEquals({'stamp in lib/builder.dart'});
  });

  test('reads a scanned directory that a scan of the package skips', () {
    write('build/plugin/pubspec.yaml', '''
name: plugin
flutter: {plugin: {platforms: {linux: {dartPluginClass: PluginLinux}}}}
''');
    write('build/plugin/lib/plugin.dart', '');

    check(
      read(scanned: 'build').entryPoints.single.files,
    ).deepEquals(['build/plugin/lib/**']);
  });

  test('leaves out a directory that cannot be listed', () {
    write('lib/core.dart', '');
    write('data/file.dart', '');

    check(
      withUnlistable(
        p.join(tempDir.path, 'data'),
        () => read(scanned: 'lib'),
      ).entryPoints,
    ).isEmpty;
  });
}

extension on Subject<ProjectConfig> {
  Subject<Set<String>> get rules =>
      has('rules', (c) => {for (final rule in c.entryPoints) '$rule'});
  Subject<List<String>> get generatedGlobs =>
      has('generatedGlobs', (c) => c.generatedGlobs);
  Subject<List<Object>> get translations =>
      has('translations', (c) => c.translations);
}
