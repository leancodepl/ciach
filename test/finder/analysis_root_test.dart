@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:ciach/src/finder.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/remove/remover.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/finder_log.dart';
import '../support/package_config.dart';

void main() {
  // A two-package monorepo wired by a `path:` dependency, the layout whose
  // cross-package references need `--analysis-root`.
  //
  // The `package_config.json` files are hand-written, and mirror what pub
  // generates: `core` sees only itself, `app` sees both. A `core` config that
  // also listed `app` would put both in one analysis context and hide the
  // false positive under test.
  late Directory repo;
  late String corePath;
  late String appFile;

  void write(String path, String contents) => File(p.join(repo.path, path))
    ..createSync(recursive: true)
    ..writeAsStringSync(contents);

  setUp(() {
    repo = .systemTemp.createTempSync('ciach_analysis_root_');
    corePath = p.join(repo.path, 'pkgs', 'core');
    appFile = p.join(repo.path, 'pkgs', 'app', 'lib', 'app.dart');

    write('pkgs/core/pubspec.yaml', '''
name: core
version: 1.0.0
environment:
  sdk: ^3.10.0
''');
    write('pkgs/app/pubspec.yaml', '''
name: app
environment:
  sdk: ^3.10.0
dependencies:
  core:
    path: ../core
''');
    write('pkgs/core/lib/core.dart', '''
/// Called only from the sibling `app` package.
void usedByApp() {}

/// Called from nowhere at all.
void deadEverywhere() {}
''');
    write('pkgs/app/lib/app.dart', '''
import 'package:core/core.dart';

void main() => usedByApp();
''');
    // `core` has no dependencies, so pub would list only `core` here.
    write(
      'pkgs/core/.dart_tool/package_config.json',
      packageConfig({'core': '.'}),
    );
    write(
      'pkgs/app/.dart_tool/package_config.json',
      packageConfig({'app': '.', 'core': '../core'}),
    );
  });

  tearDown(() => repo.deleteSync(recursive: true));

  Future<FinderResult> run({String? analysisRoot}) =>
      Ciach(.new(rootPath: corePath, analysisRootPath: analysisRoot)).run();

  Set<String> namesOf(FinderResult result) => {
    for (final decl in result.unused) decl.name,
  };

  test('without an analysis root a sibling package is invisible', () async {
    final result = await run();

    // `app` calls it, nothing in `core` does, and `app` is outside the
    // analyzed root.
    expect(namesOf(result), {'usedByApp', 'deadEverywhere'});
  });

  test('an analysis root above the package counts its references', () async {
    final result = await run(analysisRoot: repo.path);

    expect(namesOf(result), {'deadEverywhere'});
  });

  test('widening does not scan the sibling package', () async {
    final result = await run(analysisRoot: repo.path);

    // Only `core` is scanned, so paths stay relative to it.
    expect(result.filesScanned, 1);
    expect(result.unused.map((d) => d.filePath), everyElement('lib/core.dart'));
  });

  test('the analysis root may be the package itself', () async {
    final result = await run(analysisRoot: corePath);

    expect(namesOf(result), {'usedByApp', 'deadEverywhere'});
  });

  test('FinderOptions makes both paths absolute and normalized', () {
    final options = FinderOptions(
      rootPath: 'pkgs/./core',
      analysisRootPath: 'pkgs/core/..',
    );

    expect(options.rootPath, p.join(Directory.current.path, 'pkgs', 'core'));
    expect(options.analysisRootPath, p.join(Directory.current.path, 'pkgs'));
  });

  test('an analysis root beside the scanned one is rejected', () {
    final options = FinderOptions(
      rootPath: corePath,
      analysisRootPath: p.join(repo.path, 'pkgs', 'app'),
    );

    // Rejected before the analysis server starts, so this costs nothing.
    expect(Ciach(options).run(), throwsArgumentError);
  });

  test('--remove only touches the scanned package', () async {
    final before = File(appFile).readAsStringSync();
    final result = await run(analysisRoot: repo.path);

    removeDeclarations(result.unused, corePath);

    final core = File(p.join(corePath, 'lib', 'core.dart')).readAsStringSync();
    expect(core, contains('usedByApp'));
    expect(core, isNot(contains('deadEverywhere')));
    // The sibling package is analyzed, never edited.
    expect(File(appFile).readAsStringSync(), before);
  });

  group('a pub workspace', () {
    late String workspace;

    setUp(() {
      // One package config at the root, as pub writes it for a workspace.
      workspace = p.join(repo.path, 'ws');
      write('ws/pubspec.yaml', '''
name: ws
workspace: [core, app]
''');
      write(
        'ws/.dart_tool/package_config.json',
        packageConfig({'ws': '.', 'core': 'core', 'app': 'app'}),
      );
      write('ws/core/pubspec.yaml', 'name: core\nresolution: workspace\n');
      write('ws/core/lib/a.dart', '''
class A {}

class Dead {}
''');
      write('ws/app/pubspec.yaml', '''
name: app
resolution: workspace
dependencies: {core: any}
''');
      write('ws/app/bin/m.dart', '''
import 'package:core/a.dart';

void main() => print(A());
''');
    });

    Future<FinderResult> runCore({String? analysisRoot}) => Ciach(
      .new(rootPath: p.join(workspace, 'core'), analysisRootPath: analysisRoot),
    ).run();

    test(
      'the uses in `bin/` of another member count when one is scanned',
      () async {
        final lines = finderLog(.CONFIG);

        final result = await runCore();

        expect(namesOf(result), {'Dead'});
        expect(result.filesScanned, 1);
        expect(
          lines,
          contains(
            'Analyzing within $workspace: references outside the scanned package count.',
          ),
        );
      },
    );

    test(
      'an analysis root that is the member itself leaves out the uses in `bin/` of another member',
      () async {
        final result = await runCore(analysisRoot: p.join(workspace, 'core'));

        expect(namesOf(result), {'A', 'Dead'});
      },
    );

    test(
      '`-v` names a package outside the workspace that depends on the member by `path:`',
      () async {
        Directory(p.join(repo.path, '.git')).createSync();
        write('outside/pubspec.yaml', '''
name: outside
dependencies:
  core: {path: ../ws/core}
''');
        final lines = finderLog(.CONFIG);

        await runCore();

        expect(
          lines,
          contains(
            'Not counting uses in ${p.relative(p.join(repo.path, 'outside'))}, which depend on this package by `path:`: '
            '`--analysis-root ${p.relative(repo.path)}` counts them, `--analysis-root ${p.relative(workspace)}` silences this.',
          ),
        );
      },
    );
  });
}
