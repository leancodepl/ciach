/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:convert';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:ciach/src/workspace/server_cache.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/package_config.dart';
import '../support/temp_dir.dart';

void main() {
  late Directory tmp;

  String path(String relative) => p.normalize(p.join(tmp.path, relative));

  String uri(String relative) =>
      Uri.directory(tmp.path).resolve(relative).toString();

  void write(String path, String contents) => tmp.write(path, contents);

  Map<String, String> editsIn(String scanned, {String? analysisRoot}) {
    final rootPath = path(scanned);
    final outerPath = path(analysisRoot ?? scanned);
    return editsWithPath(
      rootPath: rootPath,
      analysisRoot: outerPath,
      dartFiles: dartFilesUnder(rootPath: rootPath, analysisRoot: outerPath),
    );
  }

  setUp(() => tmp = createTempDir());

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
    return editsIn(scanned);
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

      check(
        editsIn(
          'ws/app',
        ).map((path, content) => .new(path, jsonDecode(content))),
      ).deepEquals({
        path(inWorkspace): {
          ...jsonDecode(workspace) as Map<String, Object?>,
          'ciachPath': path(inWorkspace),
        },
        path(inNested): {
          ...jsonDecode(nested) as Map<String, Object?>,
          'ciachPath': path(inNested),
        },
      });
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

      check(
        editsIn('ws/build/scanned', analysisRoot: 'ws').keys,
      ).unorderedEquals(configs.map(path));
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

      check(editsIn('ws').keys).deepEquals([path(inWorkspace)]);
    },
    testOn: '!windows',
    timeout: const .new(.new(seconds: 30)),
  );

  test('finds a package config with an invalid root', () {
    write(
      inWorkspace,
      packageConfig({'ws': '.'}).replaceAll('../', 'http://[x'),
    );

    check(editsIn('ws').keys).deepEquals([path(inWorkspace)]);
  });

  test('leaves out a package config above the one that applies', () {
    write(inWorkspace, unclearConfig('ws', '.'));
    write(inNested, unclearConfig('nested', '.'));

    check(editsIn('ws/app/nested').keys).deepEquals([path(inNested)]);
  });

  test('leaves out a package config that is not a JSON map', () {
    write(inWorkspace, 'not JSON');
    write(inNested, '[]');
    write('ws/app/nested/lib/a.dart', '');

    check(editsIn('ws')).isEmpty;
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
      check(editsWith()).isEmpty;
      check(editsWith(depRoot: 'dep')).isEmpty;
      check(editsWith(depRoot: 'cache/git/dep')).isEmpty;
      check(editsWith(depRoot: 'ws/packages/dep', mid: importsApp)).isEmpty;
    });

    test('is edited when it depends on a package inside, also indirectly', () {
      check(
        editsWith(midDependencies: const ['app']),
      ).deepEquals(editsOfFiles(hosted, ''));
      const inFlutter = 'flutter/packages/dep';
      check(
        editsWith(
          depRoot: inFlutter,
          flutterRoot: 'flutter',
          midDependencies: const ['app'],
        ),
      ).deepEquals(editsOfFiles(inFlutter, ''));
    });

    test(
      'is edited when it imports a package inside that it may not declare',
      () {
        for (final depRoot in const ['dep', 'cache/git/dep']) {
          check(
            editsWith(depRoot: depRoot, mid: importsApp),
          ).deepEquals(editsOfFiles(depRoot, importsApp));
        }
        final edits = editsOfFiles(hosted, importsApp);
        check(editsWith(mid: importsApp, inGraph: false)).deepEquals(edits);
        check(editsWith(mid: importsApp, pubCache: null)).deepEquals(edits);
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
          return editsIn('ws').keys;
        }

        check(
          editsWithUser(uri('user')),
        ).deepEquals([path('user/lib/user.dart')]);
        // `user` is in every directory that has both `ws` and `sibling`.
        check(editsWithUser('../../user')).isEmpty;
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
      final edits = editsIn('ws');
      check(edits)
        ..has(
          'keys',
          (m) => m.keys,
        ).deepEquals([path('helper/lib/helper.dart')])
        ..has('values.single', (m) => m.values.single).which(
          .it()
            ..startsWith('$importsApp\n// ciach ')
            ..contains(jsonEncode(path('ws/a')))
            ..contains(jsonEncode(path('ws/b'))),
        );
    });
  });

  group('the package config is edited', () {
    test('when a file inside may import a file outside', () {
      final directives = {
        "// '/../../..'\nimport '../lib/a.dart';": <String>[],
        "import 'dart:io';\nimport 'package:dep/dep.dart';": <String>[],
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
      check({
        for (final directive in directives.keys)
          directive: () {
            write('ws/tool/a.dart', directive);
            return editsWith().keys;
          }(),
      }).deepEquals(directives);
    });

    test(
      'when a file in a dot directory of the scanned package may import a file outside',
      () {
        write(
          'ws/build/member/.github/a.dart',
          "import '../../../../shared/a.dart';",
        );
        check(editsWith()).isEmpty;
        check(
          editsWith(scanned: 'ws/build/member').keys,
        ).deepEquals([path(inWorkspace)]);
      },
    );

    test(
      'when a package outside may import a file by an absolute path or one that is not a Dart file',
      () {
        final directives = {
          "import '/src/a.dart';": <String>[],
          "import '../../../a.dart';": <String>[],
          "import 'file:///a.dart';": [path(inWorkspace)],
          "part 'a.txt';": [path(inWorkspace)],
        };
        check({
          for (final directive in directives.keys)
            directive: editsWith(depRoot: 'dep', mid: directive).keys,
        }).deepEquals(directives);
      },
    );

    test('when ciach opens a file outside that may use a package inside', () {
      const config = 'ws/app/.dart_tool/package_config.json';
      write('ws/app/lib/app.dart', '');
      write('ws/helper/lib/helper.dart', importsApp);
      write(config, packageConfig({'app': '.', 'helper': '../helper'}));
      check(
        editsIn('ws/app', analysisRoot: 'ws').keys,
      ).deepEquals([path(config)]);
    });

    test('when it does not name the pub cache by a path', () {
      check(
        editsWith(pubCache: 'https://pub.dev').keys,
      ).deepEquals([path(inWorkspace)]);
    });
  });
}
