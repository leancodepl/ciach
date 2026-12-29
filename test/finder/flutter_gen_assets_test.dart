@Timeout(Duration(minutes: 5))
library;

/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/cli/options.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/package_config.dart';
import '../support/temp_dir.dart';
import '../support/temp_package.dart';

const _header = '''
// dart format width=80

/// GENERATED CODE - DO NOT MODIFY BY HAND
/// *****************************************************
///  FlutterGen
/// *****************************************************

// coverage:ignore-file
// ignore_for_file: type=lint
''';

/// The start of the class that FlutterGen writes for the images. The real one
/// uses Flutter's widgets.
const _assetGenImage = r'''
class AssetGenImage {
  const AssetGenImage(this._assetName, {this.flavors = const {}});

  final String _assetName;

  final Set<String> flavors;

  String get path => _assetName;

  String get keyName => 'packages/app/$_assetName';
}
''';

void main() {
  /// Runs ciach on [package] as the CLI does.
  Future<FinderResult> scan(
    Directory package, [
    List<String> arguments = const [],
  ]) => Ciach(
    resolveOptions(
      resolveConfiguration([package.path, ...arguments], const .empty()),
      progressDefault: false,
      detectedCi: null,
    ).finder,
  ).run();

  /// Writes a package whose `lib/gen/assets.gen.dart` is [generated], without
  /// its header, with the files in [assets] and the other [files].
  Directory writePackage({
    required String generated,
    required List<String> assets,
    required Map<String, String> files,
  }) => writeTempPackage('app', {
    'lib/gen/assets.gen.dart': [_header, generated, _assetGenImage].join('\n'),
    for (final asset in assets) asset: '',
    ...files,
  });

  group('the dot-delimiter style', () {
    late Directory package;

    setUp(
      () => package = writePackage(
        generated: r'''
class $AssetsIconsGen {
  const $AssetsIconsGen();

  /// File path: assets/icons/home.png
  AssetGenImage get home => const AssetGenImage('assets/icons/home.png');

  /// File path: assets/icons/package.png
  AssetGenImage get package => const AssetGenImage('assets/icons/package.png');

  /// Directory path: assets/icons
  String get path => 'assets/icons';

  /// List of all assets
  List<AssetGenImage> get values => [home, package];
}

class $AssetsImagesGen {
  const $AssetsImagesGen();

  /// Directory path: assets/images/2.0x
  $AssetsImages20xGen get a20x => const $AssetsImages20xGen();

  /// File path: assets/images/deleted.png
  AssetGenImage get deleted => const AssetGenImage('assets/images/deleted.png');

  /// File path: assets/images/logo.png
  AssetGenImage get logo => const AssetGenImage('assets/images/logo.png');

  /// File path: assets/images/used.png
  AssetGenImage get used =>
      const AssetGenImage('assets/images/used.png', flavors: {'dev'});

  /// File path: assets/images/used_by_dead_code.png
  AssetGenImage get usedByDeadCode =>
      const AssetGenImage('assets/images/used_by_dead_code.png');

  /// Directory path: assets/images
  String get path => 'assets/images';

  /// List of all assets
  List<AssetGenImage> get values => [deleted, logo, used, usedByDeadCode];
}

class $AssetsImages20xGen {
  const $AssetsImages20xGen();

  /// File path: assets/images/2.0x/used.png
  AssetGenImage get used => const AssetGenImage('assets/images/2.0x/used.png');

  /// List of all assets
  List<AssetGenImage> get values => [used];
}

abstract final class Assets {
  static const String changelog = 'CHANGELOG.md';
  static const $AssetsIconsGen icons = $AssetsIconsGen();
  static const $AssetsImagesGen images = $AssetsImagesGen();

  /// List of all assets
  static List<String> get values => [changelog];
}
''',
        assets: [
          'CHANGELOG.md',
          'assets/icons/home.png',
          'assets/icons/package.png',
          'assets/images/logo.png',
          'assets/images/used.png',
          'assets/images/used_by_dead_code.png',
          'assets/images/2.0x/used.png',
        ],
        files: {
          'bin/main.dart': '''
import 'package:app/gen/assets.gen.dart';

void main() => print(Assets.images.used.path);

void dead() => print(Assets.images.usedByDeadCode);
''',
        },
      ),
    );

    test(
      'reports the assets whose getters only `values` uses, report-only, and none of the other generated code',
      () async {
        final result = await scan(package);
        const file = 'lib/gen/assets.gen.dart';

        check([
          for (final d in result.unused)
            (d.filePath, d.qualifiedName, d.removalBlocked, d.hint),
        ]).unorderedEquals([
          ('bin/main.dart', 'dead', false, null),
          for (final (name, asset) in [
            (r'$AssetsIconsGen.home', 'assets/icons/home.png'),
            (r'$AssetsIconsGen.package', 'assets/icons/package.png'),
            (r'$AssetsImagesGen.logo', 'assets/images/logo.png'),
            (
              r'$AssetsImagesGen.usedByDeadCode',
              'assets/images/used_by_dead_code.png',
            ),
            ('Assets.changelog', 'CHANGELOG.md'),
          ])
            (
              file,
              name,
              true,
              'generated by FlutterGen; remove $asset instead',
            ),
        ]);
      },
    );

    test(
      'the assets of a directory are used when code uses its `values`',
      () async {
        package.write('bin/main.dart', '''
import 'package:app/gen/assets.gen.dart';

void main() => print(Assets.images.values);
''');

        check((await scan(package)).unused).qualifiedNames.unorderedEquals([
          r'$AssetsIconsGen.home',
          r'$AssetsIconsGen.package',
          'Assets.changelog',
        ]);
      },
    );

    test(
      'the assets below a directory are used when code uses its `path`',
      () async {
        package.write('bin/main.dart', r'''
import 'package:app/gen/assets.gen.dart';

void main([String x = '']) => print('${Assets.icons.path}/$x.png');
''');

        check((await scan(package)).unused).qualifiedNames.unorderedEquals([
          r'$AssetsImagesGen.logo',
          r'$AssetsImagesGen.used',
          r'$AssetsImagesGen.usedByDeadCode',
          'Assets.changelog',
        ]);
      },
    );

    test(
      'finds the same when `analysis_options.yaml` excludes the file',
      () async {
        final before = await scan(package);
        package.write('analysis_options.yaml', '''
analyzer:
  exclude: ['**/*.gen.dart']
''');

        check(
          (await scan(package)).unused,
        ).qualifiedNames.deepEquals(before.unused.map((d) => d.qualifiedName));
      },
    );

    test(
      'scans the file neither with a `--generated-glob` for it nor with `--no-project-config`',
      () async {
        final results = {
          for (final argument in [
            '--generated-glob=lib/gen/**',
            '--no-project-config',
          ])
            argument: (await scan(package, [
              argument,
            ])).unused.map((d) => d.qualifiedName).toList(),
        };

        check(results).deepEquals({
          '--generated-glob=lib/gen/**': ['dead'],
          '--no-project-config': ['dead'],
        });
      },
    );

    test(
      'a file of the same name without the banner of FlutterGen is generated code',
      () async {
        package.write('lib/gen/assets.gen.dart', '''
abstract final class Assets {
  static const images = Images();
}

class Images {
  const Images();

  String get used => 'assets/images/used.png';
  String get usedByDeadCode => 'assets/images/used_by_dead_code.png';
  String get logo => 'assets/images/logo.png';
}
''');

        check((await scan(package)).unused).qualifiedNames.deepEquals(['dead']);
      },
    );
  });

  group('the flat styles, with a package parameter', () {
    late Directory package;

    setUp(
      () => package = writePackage(
        generated: '''
abstract final class MyAssets {
  static const String package = 'app';

  /// File path: assets/data/countries.json
  static const String data_countries =
      'packages/app/assets/data/countries.json';

  /// File path: assets/images/logo.png
  static const AssetGenImage images_logo = AssetGenImage(
    'assets/images/logo.png',
  );

  /// List of all assets
  static List<dynamic> get values => [data_countries, images_logo];
}
''',
        assets: ['assets/data/countries.json', 'assets/images/logo.png'],
        files: {'bin/main.dart': 'void main() {}\n'},
      ),
    );

    test('reports the constants of the assets', () async {
      check((await scan(package)).unused.map((d) => d.hint)).deepEquals([
        'generated by FlutterGen; remove assets/data/countries.json instead',
        'generated by FlutterGen; remove assets/images/logo.png instead',
      ]);
    });

    test('every asset is used when code uses `values`', () async {
      package.write('bin/main.dart', '''
import 'package:app/gen/assets.gen.dart';

void main() => print(MyAssets.values);
''');

      check((await scan(package)).unused).isEmpty;
    });

    test(
      'reports no asset of a package in `--exported-packages`, because its users can load one by its path',
      () async {
        Directory(p.join(package.path, 'lib/src')).createSync();
        // No other package can import this file.
        Directory(
          p.join(package.path, 'lib/gen'),
        ).renameSync(p.join(package.path, 'lib/src/gen'));

        check((await scan(package, ['--exported-packages=**'])).unused).isEmpty;
      },
    );

    test(
      'reports the assets of a package next to one in `--exported-packages`',
      () async {
        package
          ..write('ui/pubspec.yaml', 'name: ui\n')
          ..write(
            'ui/.dart_tool/package_config.json',
            packageConfig({'ui': '.'}),
          )
          ..write('ui/lib/ui.dart', 'void exported() {}\n');

        final result = await scan(package, ['--exported-packages=ui']);

        check(
          result.unused.map((d) => d.name),
        ).deepEquals(['data_countries', 'images_logo']);
      },
    );

    test(
      'names an asset of a nested package by its path from the scanned directory',
      () async {
        final root = createTempDir()
          ..write('pubspec.yaml', 'name: root\n')
          ..write(
            '.dart_tool/package_config.json',
            packageConfig({'root': '.'}),
          );
        package
          ..renameSync(p.join(root.path, 'app'))
          // Deleted after the test.
          ..createSync();

        check((await scan(root)).unused.map((d) => d.hint)).deepEquals([
          'generated by FlutterGen; remove app/assets/data/countries.json instead',
          'generated by FlutterGen; remove app/assets/images/logo.png instead',
        ]);
      },
    );
  });

  group('the path of an asset', () {
    /// Returns the assets that a scan reports in a package with [files] and
    /// the assets `assets/flags/de.png`, `assets/icon.png` and
    /// `assets/list.json`.
    Future<List<String>> unusedWith(Map<String, String> files) async {
      final package = writePackage(
        generated: '''
abstract final class Assets {
  static const AssetGenImage de = AssetGenImage('assets/flags/de.png');
  static const AssetGenImage icon = AssetGenImage('assets/icon.png');
  static const String list = 'assets/list.json';
}
''',
        assets: ['assets/flags/de.png', 'assets/icon.png', 'assets/list.json'],
        files: {'bin/main.dart': 'void main() {}\n', ...files},
      );
      final result = await scan(package);
      return [for (final d in result.unused) d.name];
    }

    Future<List<String>> unusedWithMain(String body) =>
        unusedWith({'bin/main.dart': 'void main([String x = ""]) => $body;\n'});

    test('in a Dart string is a use', () async {
      check(
        await unusedWithMain("print('packages/app/assets/icon.png')"),
      ).deepEquals(['de', 'list']);
    });

    test('in a comment is not a use', () async {
      check(
        await unusedWithMain("print('') /* 'assets/icon.png' */"),
      ).deepEquals(['de', 'icon', 'list']);
    });

    test('is used when a Dart string has the start of it', () async {
      const starts = [
        r"print('assets/flags/$x.png')",
        r"print('packages/app/assets/flags/$x.png')",
        r"print('$x/assets/fl${x}ags/de.png')",
        "print('assets/flags' + x)",
      ];

      check({
        for (final start in starts) start: await unusedWithMain(start),
      }).deepEquals({
        for (final start in starts) start: ['icon', 'list'],
      });
    });

    test(
      'is used when a Dart string is its first directory, but not when that is a word in it',
      () async {
        check(await unusedWithMain("print(['assets', x])")).isEmpty;
        check(
          await unusedWithMain("print('assets of a company')"),
        ).deepEquals(['de', 'icon', 'list']);
      },
    );

    test(
      'is used when a file whose strings are unknown has its first directory',
      () async {
        check(
          await unusedWith({
            'lib/broken.dart': "void f() { print('assets of a company');\n",
          }),
        ).deepEquals(['f']);
      },
    );

    test('in a YAML file at the root of the package is a use', () async {
      check(
        await unusedWith({
          'pubspec.yaml': '''
name: app
environment: {sdk: ^3.13.0}
flutter:
  fonts: [{family: Icons, fonts: [{asset: assets/icon.png}]}]
flutter_native_splash:
  web: [{image: assets/list.json}]
''',
        }),
      ).deepEquals(['de']);
      check(
        await unusedWith({
          'icons.yml': 'image: {{unparsable}} assets/icon.png',
        }),
      ).deepEquals(['de', 'list']);
    });

    test('where pubspec.yaml registers it is not a use', () async {
      check(
        await unusedWith({
          'pubspec.yaml': '''
name: app
environment: {sdk: ^3.13.0}
flutter:
  assets:
    - assets/icon.png
    - path: assets/flags/
      flavors: [dev]
  deferred-components:
    - {name: lists, assets: [assets/list.json]}
''',
        }),
      ).deepEquals(['de', 'icon', 'list']);
    });

    test('is used when another asset has the name of the file', () async {
      check(
        await unusedWith({
          'assets/list.json': '{"name": "list.json", "flags": ["de.png"]}',
        }),
      ).deepEquals(['icon', 'list']);
      check(
        await unusedWith({'assets/list.json': 'icon.png, flags/de.png'}),
      ).deepEquals(['list']);
    });

    test(
      'is used when another asset has the name of the file, also without an extension or in two directories',
      () async {
        final package = writePackage(
          generated: '''
abstract final class Assets {
  static const String license = 'assets/LICENSE';
  static const String first = 'assets/a/list.json';
  static const String second = 'assets/b/list.json';
}
''',
          assets: ['assets/b/list.json'],
          files: {
            'assets/LICENSE': 'LICENSE',
            'assets/a/list.json': 'See the LICENSE, not list.json.',
            'bin/main.dart': 'void main() {}\n',
          },
        );

        final result = await scan(package);

        check([for (final d in result.unused) d.name]).deepEquals(['first']);
      },
    );
  });
}
