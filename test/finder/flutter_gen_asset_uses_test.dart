@Timeout(Duration(minutes: 5))
library;

/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/flutter_gen.dart';

void main() {
  group('the path of an asset', () {
    /// Returns the assets that a scan reports in a package with [files] and
    /// the assets `assets/flags/de.png`, `assets/icon.png` and
    /// `assets/list.json`.
    Future<List<String>> unusedWith(Map<String, String> files) async {
      final package = writeFlutterGenPackage(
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
      final result = await scanAsCli(package);
      return [for (final d in result.unused) d.name];
    }

    Future<List<String>> unusedWithMain(String body) =>
        unusedWith({'bin/main.dart': 'void main([String x = ""]) => $body;\n'});

    test('in a Dart string is a use', () async {
      check(
        await unusedWithMain("print('packages/app/assets/icon.png')"),
      ).deepEquals(['de', 'list']);
    });

    test('is used when a Dart string has the name of the file', () async {
      const names = [
        "print('icon.png')",
        r"print('$x/icon.png')",
        r"print('ico\u006e.png')",
      ];

      check({
        for (final name in names) name: await unusedWithMain(name),
      }).deepEquals({
        for (final name in names) name: ['de', 'list'],
      });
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
        r"print('$x/assets/fl${x}ags/$x.png')",
        r"print('asset:///assets/flags/$x.png')",
        r"print('./assets/flags/$x.png')",
        r"print('See assets/flags/$x.png')",
        r"print('flags/$x.png')",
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
      check(
        await unusedWith({'slang.yaml': 'input_directory: assets/flags'}),
      ).deepEquals(['icon', 'list']);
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

    test(
      'is used when an asset without a getter has the name of the file',
      () async {
        check(
          await unusedWith({
            'pubspec.yaml': '''
name: app
environment: {sdk: ^3.13.0}
flutter:
  assets:
    - assets/data/
    - path: assets/menu.json
''',
            'assets/data/flags.json': 'de.png',
            'assets/menu.json': 'icon.png',
            'assets/unregistered.json': 'list.json',
          }),
        ).deepEquals(['list']);
      },
    );

    test('is used when a binary asset has the name of the file', () async {
      final package = writeFlutterGenPackage(
        generated: '''
abstract final class Assets {
  static const String car = 'assets/car.glb';
  static const String paint = 'assets/paint.png';
}
''',
        assets: ['assets/paint.png'],
        files: {'bin/main.dart': 'void main() {}\n'},
      );
      File(p.join(package.path, 'assets/car.glb')).writeAsBytesSync([
        ...[0x67, 0xff, 0xfe, 0x00],
        ...'"paint.png"'.codeUnits,
      ]);

      check(
        (await scanAsCli(package)).unused.map((d) => d.name),
      ).deepEquals(['car']);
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
        final package = writeFlutterGenPackage(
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

        final result = await scanAsCli(package);

        check([for (final d in result.unused) d.name]).deepEquals(['first']);
      },
    );
  });
}
