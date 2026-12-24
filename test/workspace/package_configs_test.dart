/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:convert';
import 'dart:io';

import 'package:ciach/src/workspace/package_configs.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/package_config.dart';

void main() {
  late Directory tmp;

  String path(String relative) => p.normalize(p.join(tmp.path, relative));

  void write(String relative, String contents) => File(path(relative))
    ..createSync(recursive: true)
    ..writeAsStringSync(contents);

  setUp(() => tmp = .systemTemp.createTempSync('ciach_package_configs_'));

  tearDown(() => tmp.deleteSync(recursive: true));

  const inWorkspace = 'ws/.dart_tool/package_config.json';
  const inNested = 'ws/app/nested/.dart_tool/package_config.json';

  test(
    'adds its path to the package config of a parent directory and of a nested package',
    () {
      final workspace = packageConfig({'app': 'app'});
      final nested = packageConfig({'nested': '.'});
      write(inWorkspace, workspace);
      write('ws/app/pubspec.yaml', 'name: app');
      write(inNested, nested);
      write('ws/app/nested/lib/a.dart', '');
      write('ws/other/.dart_tool/package_config.json', nested);
      write('ws/other/lib/a.dart', '');

      expect(
        packageConfigsWithPath(
          rootPath: path('ws/app'),
          analysisRoot: path('ws/app'),
        ).map((path, content) => .new(path, jsonDecode(content))),
        {
          path(inWorkspace): {
            ...jsonDecode(workspace) as Map<String, Object?>,
            'ciachPath': path(inWorkspace),
          },
          path(inNested): {
            ...jsonDecode(nested) as Map<String, Object?>,
            'ciachPath': path(inNested),
          },
        },
      );
    },
  );

  test(
    'finds the package configs in directories that a scan skips and behind symbolic links',
    () {
      final configs = [
        for (final package in [
          'ws/build/generated',
          'ws/linked',
          'ws/.github/tool',
          'ws/build/scanned/node_modules/inner',
        ])
          '$package/.dart_tool/package_config.json',
      ];
      write('real/.dart_tool/package_config.json', packageConfig({'r': '.'}));
      for (final config in configs) {
        if (!config.startsWith('ws/linked')) {
          write(config, packageConfig({'a': '.'}));
        }
      }
      write('ws/.github/tool/a.dart', '');
      Link(path('ws/linked')).createSync(path('real'));
      // A link to a parent directory must not repeat the search.
      Link(path('ws/build/loop')).createSync(path('ws'));

      expect(
        packageConfigsWithPath(
          rootPath: path('ws/build/scanned'),
          analysisRoot: path('ws'),
        ).keys,
        unorderedEquals(configs.map(path)),
      );
    },
    testOn: '!windows',
  );

  test(
    'enters a directory once when directories link to each other',
    () {
      const names = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k'];
      for (final name in names) {
        write('ws/$name/a.dart', '');
        for (final other in names) {
          Link(path('ws/$name/to_$other')).createSync(path('ws/$other'));
        }
      }
      write(inWorkspace, packageConfig({'ws': '.'}));

      expect(
        packageConfigsWithPath(
          rootPath: path('ws'),
          analysisRoot: path('ws'),
        ).keys,
        [path(inWorkspace)],
      );
    },
    testOn: '!windows',
    timeout: const .new(.new(seconds: 30)),
  );

  test('finds a package config with an invalid root', () {
    write(
      inWorkspace,
      packageConfig({'ws': '.'}).replaceAll('../', 'http://[x'),
    );

    expect(
      packageConfigsWithPath(
        rootPath: path('ws'),
        analysisRoot: path('ws'),
      ).keys,
      [path(inWorkspace)],
    );
  });

  test('leaves out a package config above the one that applies', () {
    write(inWorkspace, packageConfig({'ws': '.'}));
    write(inNested, packageConfig({'nested': '.'}));

    expect(
      packageConfigsWithPath(
        rootPath: path('ws/app/nested'),
        analysisRoot: path('ws/app/nested'),
      ).keys,
      [path(inNested)],
    );
  });

  test('leaves out a package config that is not a JSON map', () {
    write(inWorkspace, 'not JSON');
    write(inNested, '[]');
    write('ws/app/nested/lib/a.dart', '');

    expect(
      packageConfigsWithPath(rootPath: path('ws'), analysisRoot: path('ws')),
      isEmpty,
    );
  });

  group('a package config with a package graph', () {
    // `app` is in the directory of the package config, `dep` isn't.
    Iterable<String> configsWith({
      required String depRoot,
      List<String> depDependencies = const [],
      String? pubCache = 'cache',
      String? flutterRoot,
      String scanned = 'ws',
      bool inGraph = true,
    }) {
      write('$depRoot/lib/dep.dart', '');
      write(
        inWorkspace,
        jsonEncode({
          ...jsonDecode(packageConfig({'app': '.', 'dep': '../$depRoot'}))
              as Map<String, Object?>,
          if (pubCache != null)
            'pubCache': Uri.directory(tmp.path).resolve(pubCache).toString(),
          if (flutterRoot != null)
            'flutterRoot': Uri.directory(
              tmp.path,
            ).resolve(flutterRoot).toString(),
        }),
      );
      write(
        'ws/.dart_tool/package_graph.json',
        jsonEncode({
          'packages': [
            {
              'name': 'app',
              'dependencies': ['dep'],
            },
            if (inGraph) {'name': 'dep', 'dependencies': depDependencies},
          ],
        }),
      );
      return packageConfigsWithPath(
        rootPath: path(scanned),
        analysisRoot: path(scanned),
      ).keys;
    }

    const hosted = 'cache/hosted/pub.dev/dep-1.0.0';

    test('is left out when no package outside can use a package inside', () {
      expect(configsWith(depRoot: hosted), isEmpty);
      expect(configsWith(depRoot: 'ws/packages/dep'), isEmpty);
      expect(
        configsWith(depRoot: 'flutter/packages/dep', flutterRoot: 'flutter'),
        isEmpty,
      );
    });

    test('is returned when a hosted package depends on a package inside', () {
      expect(configsWith(depRoot: hosted, depDependencies: const ['app']), [
        path(inWorkspace),
      ]);
    });

    test('is returned when a package outside may not declare a package', () {
      expect(configsWith(depRoot: 'dep'), [path(inWorkspace)]);
      expect(configsWith(depRoot: 'cache/git/dep'), [path(inWorkspace)]);
    });

    test('is returned when it does not name the pub cache by a path', () {
      expect(
        {
          for (final pubCache in const [null, 'https://pub.dev'])
            pubCache: configsWith(depRoot: hosted, pubCache: pubCache),
        },
        {
          null: [path(inWorkspace)],
          'https://pub.dev': [path(inWorkspace)],
        },
      );
    });

    test('is returned when a file inside imports a file outside', () {
      final directives = {
        "// ignore_for_file: type=lint\nimport '../lib/a.dart';": isEmpty,
        "import 'dart:io';\nimport 'package:dep/dep.dart';": isEmpty,
        for (final outside in [
          "import '../../shared/a.dart';",
          "import '../' '../shared/a.dart';",
          "import '../' // up; then\n'../shared/a.dart';",
          // ciach doesn't read these files, so it can't tell what they import.
          "import '../.dart_tool/a.dart';",
          "import 'a.txt';",
          "import 'a.dart' if (dart.library.io) '../../shared/a.dart';",
          "import '${p.toUri(path('shared/a.dart'))}';",
          "import '${p.toUri(path('shared/a.dart')).path}';",
          "/// @docImport '''../../shared/a.dart''';\nlibrary;",
        ])
          outside: [path(inWorkspace)],
      };
      expect({
        for (final directive in directives.keys)
          directive: () {
            write('ws/tool/a.dart', directive);
            return configsWith(depRoot: hosted);
          }(),
      }, directives);
    });

    test(
      'is returned when a file in a dot directory of the scanned package imports a file outside',
      () {
        write(
          'ws/build/member/.github/a.dart',
          "import '../../../../shared/a.dart';",
        );
        expect(configsWith(depRoot: hosted), isEmpty);
        expect(configsWith(depRoot: hosted, scanned: 'ws/build/member'), [
          path(inWorkspace),
        ]);
      },
    );

    test('is returned when the graph does not have a package', () {
      expect(configsWith(depRoot: hosted, inGraph: false), [path(inWorkspace)]);
    });

    test(
      'is returned when a package inside is a link to a directory outside',
      () {
        write('real/dep/lib/dep.dart', '');
        Directory(path('ws')).createSync();
        Link(path('ws/packages')).createSync(path('real'));
        expect(configsWith(depRoot: 'ws/packages/dep'), [path(inWorkspace)]);
      },
      testOn: '!windows',
    );
  });
}
