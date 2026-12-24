/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:convert';
import 'dart:io';

import 'package:ciach/src/workspace/server_cache.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/package_config.dart';

void main() {
  late Directory tmp;

  String path(String relative) => p.normalize(p.join(tmp.path, relative));

  String uri(String relative) =>
      Uri.directory(tmp.path).resolve(relative).toString();

  void write(String relative, String contents) => File(path(relative))
    ..createSync(recursive: true)
    ..writeAsStringSync(contents);

  setUp(() => tmp = .systemTemp.createTempSync('ciach_server_cache_'));

  tearDown(() => tmp.deleteSync(recursive: true));

  // ciach can't tell where the pub cache is, so it edits the package config.
  String unclearConfig(String package, String root) => jsonEncode({
    ...jsonDecode(packageConfig({package: root})) as Map<String, Object?>,
    'pubCache': 'https://pub.dev',
  });

  const inWorkspace = 'ws/.dart_tool/package_config.json';
  const inNested = 'ws/app/nested/.dart_tool/package_config.json';

  const hosted = 'cache/hosted/pub.dev/dep-1.0.0';
  const importsApp = "import 'package:app/app.dart';";

  // `app` is in the directory of the package config. `dep`, which depends on
  // `mid`, is not.
  Map<String, String> editsWith({
    String depRoot = hosted,
    List<String> midDependencies = const [],
    String mid = '',
    String? pubCache = 'cache',
    String? flutterRoot,
    String scanned = 'ws',
    bool inGraph = true,
  }) {
    write('$depRoot/lib/dep.dart', 'final dep = 1;');
    write('$depRoot/../mid/lib/src/mid.dart', mid);
    write(
      inWorkspace,
      jsonEncode({
        ...jsonDecode(
              packageConfig({
                'app': '.',
                'dep': p.url.relative(depRoot, from: 'ws'),
                'mid': p.url.relative('$depRoot/../mid', from: 'ws'),
              }),
            )
            as Map<String, Object?>,
        if (pubCache != null) 'pubCache': uri(pubCache),
        if (flutterRoot != null) 'flutterRoot': uri(flutterRoot),
      }),
    );
    write(
      'ws/.dart_tool/package_graph.json',
      jsonEncode({
        'packages': [
          for (final (name, dependencies) in [
            ('app', ['dep']),
            ('dep', ['mid']),
            if (inGraph) ('mid', midDependencies),
          ])
            {'name': name, 'dependencies': dependencies},
        ],
      }),
    );
    return editsWithPath(rootPath: path(scanned), analysisRoot: path(scanned));
  }

  test(
    'adds its path to the package config of a parent directory and of a nested package',
    () {
      final workspace = unclearConfig('app', 'app');
      final nested = unclearConfig('nested', '.');
      write(inWorkspace, workspace);
      write('ws/app/pubspec.yaml', 'name: app');
      write(inNested, nested);
      write('ws/app/nested/lib/a.dart', '');
      write('ws/other/.dart_tool/package_config.json', nested);
      write('ws/other/lib/a.dart', '');

      expect(
        editsWithPath(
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
      write('real/.dart_tool/package_config.json', unclearConfig('r', '.'));
      for (final config in configs) {
        if (!config.startsWith('ws/linked')) {
          write(config, unclearConfig('a', '.'));
        }
      }
      write('ws/.github/tool/a.dart', '');
      Link(path('ws/linked')).createSync(path('real'));
      // A link to a parent directory must not repeat the search.
      Link(path('ws/build/loop')).createSync(path('ws'));

      expect(
        editsWithPath(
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
      write(inWorkspace, unclearConfig('ws', '.'));

      expect(
        editsWithPath(rootPath: path('ws'), analysisRoot: path('ws')).keys,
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

    expect(editsWithPath(rootPath: path('ws'), analysisRoot: path('ws')).keys, [
      path(inWorkspace),
    ]);
  });

  test('leaves out a package config above the one that applies', () {
    write(inWorkspace, unclearConfig('ws', '.'));
    write(inNested, unclearConfig('nested', '.'));

    expect(
      editsWithPath(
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
      editsWithPath(rootPath: path('ws'), analysisRoot: path('ws')),
      isEmpty,
    );
  });

  group('a package outside the directory of the package config', () {
    Map<String, String> editsOfFiles(String depRoot, String mid) => {
      for (final (file, content) in [
        ('$depRoot/lib/dep.dart', 'final dep = 1;'),
        ('$depRoot/../mid/lib/src/mid.dart', mid),
      ])
        path(file): '$content\n// ciach ${jsonEncode([path('ws')])}\n',
    };

    test('is not edited when it does not depend on a package inside', () {
      expect(editsWith(), isEmpty);
      expect(editsWith(depRoot: 'dep'), isEmpty);
      expect(editsWith(depRoot: 'cache/git/dep'), isEmpty);
      expect(editsWith(depRoot: 'ws/packages/dep', mid: importsApp), isEmpty);
    });

    test('is edited when it depends on a package inside, also indirectly', () {
      expect(
        editsWith(midDependencies: const ['app']),
        editsOfFiles(hosted, ''),
      );
      const inFlutter = 'flutter/packages/dep';
      expect(
        editsWith(
          depRoot: inFlutter,
          flutterRoot: 'flutter',
          midDependencies: const ['app'],
        ),
        editsOfFiles(inFlutter, ''),
      );
    });

    test(
      'is edited when it imports a package inside that it may not declare',
      () {
        for (final depRoot in const ['dep', 'cache/git/dep']) {
          expect(
            editsWith(depRoot: depRoot, mid: importsApp),
            editsOfFiles(depRoot, importsApp),
          );
        }
        final edits = editsOfFiles(hosted, importsApp);
        expect(editsWith(mid: importsApp, inGraph: false), edits);
        expect(editsWith(mid: importsApp, pubCache: null), edits);
      },
    );

    test(
      'is edited when it uses a package that may be in the same copy as the package config',
      () {
        write('sibling/lib/sibling.dart', '');
        write('user/lib/user.dart', "import 'package:sibling/sibling.dart';");
        Iterable<String> editsWithUser(String user) {
          write(
            inWorkspace,
            jsonEncode({
              'configVersion': 2,
              'packages': [
                for (final (name, root) in [
                  ('app', '..'),
                  ('sibling', '../../sibling'),
                  ('user', user),
                ])
                  {'name': name, 'rootUri': root, 'packageUri': 'lib/'},
              ],
            }),
          );
          return editsWithPath(
            rootPath: path('ws'),
            analysisRoot: path('ws'),
          ).keys;
        }

        expect(editsWithUser(uri('user')), [path('user/lib/user.dart')]);
        // `user` is in every directory that has both `ws` and `sibling`.
        expect(editsWithUser('../../user'), isEmpty);
      },
    );

    test('is edited once when several package configs have it', () {
      write('helper/lib/helper.dart', importsApp);
      for (final dir in const ['a', 'b']) {
        write(
          'ws/$dir/.dart_tool/package_config.json',
          packageConfig({'app': '.', 'helper': '../../helper'}),
        );
      }
      final edits = editsWithPath(
        rootPath: path('ws'),
        analysisRoot: path('ws'),
      );
      expect(edits.keys, [path('helper/lib/helper.dart')]);
      expect(
        edits.values.single,
        allOf([
          startsWith('$importsApp\n// ciach '),
          for (final dir in const ['a', 'b'])
            contains(jsonEncode(path('ws/$dir'))),
        ]),
      );
    });
  });

  group('the package config is edited', () {
    test('when a file inside may import a file outside', () {
      final directives = {
        "// '/../../..'\nimport '../lib/a.dart';": isEmpty,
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
            return editsWith().keys;
          }(),
      }, directives);
    });

    test(
      'when a file in a dot directory of the scanned package may import a file outside',
      () {
        write(
          'ws/build/member/.github/a.dart',
          "import '../../../../shared/a.dart';",
        );
        expect(editsWith(), isEmpty);
        expect(editsWith(scanned: 'ws/build/member').keys, [path(inWorkspace)]);
      },
    );

    test(
      'when a package outside may import a file by an absolute path or one that is not a Dart file',
      () {
        final directives = {
          "import '/src/a.dart';": isEmpty,
          "import '../../../a.dart';": isEmpty,
          "import 'file:///a.dart';": [path(inWorkspace)],
          "part 'a.txt';": [path(inWorkspace)],
        };
        expect({
          for (final directive in directives.keys)
            directive: editsWith(depRoot: 'dep', mid: directive).keys,
        }, directives);
      },
    );

    test('when ciach opens a file outside that may use a package inside', () {
      const config = 'ws/app/.dart_tool/package_config.json';
      write('ws/app/lib/app.dart', '');
      write('ws/helper/lib/helper.dart', importsApp);
      write(config, packageConfig({'app': '.', 'helper': '../helper'}));
      expect(
        editsWithPath(rootPath: path('ws/app'), analysisRoot: path('ws')).keys,
        [path(config)],
      );
    });

    test('when it does not name the pub cache by a path', () {
      expect(editsWith(pubCache: 'https://pub.dev').keys, [path(inWorkspace)]);
    });
  });
}
