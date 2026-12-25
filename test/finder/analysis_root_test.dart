@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/finder.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/remove/remover.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/copy_tree.dart';
import '../support/finder_log.dart';
import '../support/package_config.dart';
import '../support/temp_dir.dart';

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

  void write(String path, String contents) => repo.write(path, contents);

  setUp(() {
    repo = createTempDir();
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

  Future<FinderResult> run({String? analysisRoot}) =>
      Ciach(.new(rootPath: corePath, analysisRootPath: analysisRoot)).run();

  List<({String summary, String path})> problemsOf(FinderResult result) => [
    for (final problem in result.problems)
      (summary: problem.summary, path: problem.filePath),
  ];

  Set<String> namesOf(FinderResult result) => {
    for (final decl in result.unused) decl.name,
  };

  test('without an analysis root a sibling package is invisible', () async {
    final result = await run();

    // `app` calls it, nothing in `core` does, and `app` is outside the
    // analyzed root.
    check(namesOf(result)).deepEquals({'usedByApp', 'deadEverywhere'});
  });

  test('an analysis root above the package counts its references', () async {
    final result = await run(analysisRoot: repo.path);

    check(namesOf(result)).deepEquals({'deadEverywhere'});
  });

  test('widening does not scan the sibling package', () async {
    final result = await run(analysisRoot: repo.path);

    // Only `core` is scanned, so paths stay relative to it.
    check(result)
      ..has('filesScanned', (f) => f.filesScanned).equals(1)
      ..unused
          .has('filePaths', (it) => it.map((d) => d.filePath))
          .every(.it()..equals('lib/core.dart'));
  });

  test(
    'a script in a dot directory is not scanned, but its uses count',
    () async {
      write('pkgs/core/.github/scripts/check.dart', '''
import 'package:core/core.dart';

void main() => usedByApp();

void deadInScript() {}
''');

      final result = await run();

      check(namesOf(result)).deepEquals({'deadEverywhere'});
    },
  );

  group('with a git worktree in a dot directory', () {
    const worktree = '.claude/worktrees/fix';

    setUp(() {
      write('pkgs/core/lib/greeter.dart', '''
class Greeter {
  Greeter(this.name);
  final String name;
}

void greet() => Greeter('Ann');
''');
      write('pkgs/app/lib/greet.dart', '''
import 'package:core/greeter.dart';

void main() => greet();
''');
      copyTree(
        .new(p.join(repo.path, 'pkgs')),
        .new(p.join(repo.path, worktree, 'pkgs')),
      );
      write('$worktree/.git', 'gitdir: ../../../.git/worktrees/fix');
      // Only the worktree has this use.
      write(
        '$worktree/pkgs/app/lib/dynamic.dart',
        'void printName(dynamic greeter) => print(greeter.name);',
      );
    });

    test('its uses do not count', () async {
      final result = await run(analysisRoot: repo.path);

      check(namesOf(result)).deepEquals({'deadEverywhere', 'name'});
    });

    test('a scan of the worktree counts its own uses', () async {
      final root = p.join(repo.path, worktree);
      final result = await Ciach(
        .new(rootPath: p.join(root, 'pkgs', 'core'), analysisRootPath: root),
      ).run();

      check(namesOf(result)).deepEquals({'deadEverywhere'});
    });
  });

  test('the analysis root may be the package itself', () async {
    final result = await run(analysisRoot: corePath);

    check(namesOf(result)).deepEquals({'usedByApp', 'deadEverywhere'});
  });

  test('FinderOptions makes both paths absolute and normalized', () {
    final options = FinderOptions(
      rootPath: 'pkgs/./core',
      analysisRootPath: 'pkgs/core/..',
    );

    check(options)
      ..has(
        'rootPath',
        (f) => f.rootPath,
      ).equals(p.join(Directory.current.path, 'pkgs', 'core'))
      ..has(
        'analysisRootPath',
        (f) => f.analysisRootPath,
      ).equals(p.join(Directory.current.path, 'pkgs'));
  });

  test('an analysis root beside the scanned one is rejected', () {
    final options = FinderOptions(
      rootPath: corePath,
      analysisRootPath: p.join(repo.path, 'pkgs', 'app'),
    );

    // Rejected before the analysis server starts, so this costs nothing.
    check(Ciach(options).run()).throws<ArgumentError>();
  });

  test(
    'a directory under a given analysis root that cannot be listed stops the scan',
    () {
      final scan = withUnlistable(
        repo.path,
        () => run(analysisRoot: repo.path),
      );

      check(scan).throws<FileSystemException>(
        .it()..has('path', (e) => e.path).equals(repo.path),
      );
    },
  );

  test('--remove only touches the scanned package', () async {
    final before = File(appFile).readAsStringSync();
    final result = await run(analysisRoot: repo.path);

    removeDeclarations(result.unused, corePath);

    final core = File(p.join(corePath, 'lib', 'core.dart')).readAsStringSync();
    check(core)
      ..contains('usedByApp')
      ..doesNotContain('deadEverywhere');
    // The sibling package is analyzed, never edited.
    check(File(appFile).readAsStringSync()).equals(before);
  });

  test(
    '--remove keeps an empty file that a sibling package exports, and deletes one that only the package names',
    () async {
      write('pkgs/core/lib/exported.dart', 'void deadExported() {}\n');
      write('pkgs/core/lib/own.dart', 'void deadOwn() {}\n');
      write('pkgs/core/lib/barrel.dart', "export 'own.dart';\n");
      write(
        'pkgs/app/lib/barrel.dart',
        "export 'package:core/exported.dart';\n",
      );
      final result = await run(analysisRoot: repo.path);

      final removal = removeDeclarations(
        result.unused,
        corePath,
        analysisRootPath: repo.path,
      );

      check(removal.keptFiles.single)
        ..has('filePath', (r) => r.filePath).equals('lib/exported.dart')
        ..has(
          'namedIn',
          (r) => r.namedIn,
        ).deepEquals(['pkgs/app/lib/barrel.dart']);
      check(
        File(p.join(corePath, 'lib', 'exported.dart')).existsSync(),
      ).equals(true);
      check(
        removal.deletedFiles.map((d) => d.filePath),
      ).deepEquals(['lib/own.dart', 'lib/barrel.dart']);
    },
  );

  test('a kept file that names a deleted one is listed once', () async {
    write('pkgs/core/lib/a.dart', '''
import 'b.dart';
void deadA() {}
''');
    write('pkgs/core/lib/b.dart', 'void deadB() {}\n');
    write('pkgs/app/lib/barrel.dart', "export 'package:core/a.dart';\n");
    final result = await run(analysisRoot: repo.path);

    final removal = removeDeclarations(
      result.unused,
      corePath,
      analysisRootPath: repo.path,
    );

    check(removal)
      ..keptFiles
          .has('filePaths', (files) => files.map((k) => k.filePath))
          .deepEquals(['lib/a.dart'])
      ..deletedFiles.single
          .has('filePath', (it) => it.filePath)
          .equals('lib/b.dart');
  });

  test('--remove edits a package in a directory named build', () {
    write('build/lib/dead.dart', '');
    write('build/lib/barrel.dart', '''
export 'dead.dart';
void f() {}
''');

    removeDeclarations(
      const [],
      p.join(repo.path, 'build'),
      analysisRootPath: repo.path,
      emptyFiles: const ['lib/dead.dart'],
    );

    check(
      File(p.join(repo.path, 'build/lib/barrel.dart')).readAsStringSync(),
    ).equals('void f() {}\n');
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

        check(namesOf(result)).deepEquals({'Dead'});
        check(result.filesScanned).equals(1);
        check(lines).contains(
          'Analyzing within $workspace: references outside the scanned package count.',
        );
      },
    );

    test(
      'an analysis root that is the member itself leaves out the uses in `bin/` of another member',
      () async {
        final result = await runCore(analysisRoot: p.join(workspace, 'core'));

        check(namesOf(result)).deepEquals({'A', 'Dead'});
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

        check(lines).contains(
          'Not counting uses in ${p.relative(p.join(repo.path, 'outside'))}, which depend on this package by `path:`: '
          '`--analysis-root ${p.relative(repo.path)}` counts them, `--analysis-root ${p.relative(workspace)}` silences this.',
        );
      },
    );

    test(
      'a file of another member that cannot be read is listed as a problem',
      () async {
        final file = File(p.join(workspace, 'app', 'bin', 'm.dart'));
        // Not `chmod`: the superuser can read a file without permissions.
        file.writeAsBytesSync([
          ...file.readAsBytesSync(),
          ...latin1.encode('// é'),
        ]);

        for (final analysisRoot in [null, workspace]) {
          final result = await runCore(analysisRoot: analysisRoot);

          check(
            problemsOf(result),
          ).deepEquals([(summary: usesNotCounted, path: '../app/bin/m.dart')]);
          check(namesOf(result)).deepEquals({'A', 'Dead'});
        }
      },
    );

    test('a scanned file that cannot be read is listed once', () async {
      File(
        p.join(workspace, 'core', 'lib', 'b.dart'),
      ).writeAsBytesSync(latin1.encode('// é'));

      final result = await runCore();

      check(
        problemsOf(result),
      ).deepEquals([(summary: usesNotCounted, path: 'lib/b.dart')]);
    });

    test(
      'a directory outside the scanned member that cannot be listed is listed as a problem',
      () async {
        final result = await withUnlistable(workspace, runCore);

        check(
          problemsOf(result),
        ).deepEquals([(summary: usesNotCounted, path: '..')]);
      },
    );

    test(
      '--remove keeps an empty file that another member exports, unless the analysis root is the member itself',
      () async {
        write('ws/core/lib/gone.dart', 'class Gone {}\n');
        write('ws/app/lib/barrel.dart', "export 'package:core/gone.dart';\n");
        final core = p.join(workspace, 'core');
        final result = await runCore();

        final removal = removeDeclarations(result.unused, core);

        check(namesOf(result)).deepEquals({'Dead', 'Gone'});
        check(removal)
          ..keptFiles.single
              .has('filePath', (it) => it.filePath)
              .equals('lib/gone.dart')
          ..keptFiles.single.has('namedIn', (it) => it.namedIn).deepEquals([
            'app/lib/barrel.dart',
          ])
          ..deletedFiles.isEmpty;

        final narrow = removeDeclarations(
          const [],
          core,
          analysisRootPath: core,
          emptyFiles: const ['lib/gone.dart'],
        );

        check(narrow.deletedFiles.single.filePath).equals('lib/gone.dart');
      },
    );
  });
}

/// Runs [body] with the directory at [unlistable] failing to list. `chmod`
/// wouldn't do, because the superuser can list a directory without permissions.
T withUnlistable<T>(String unlistable, T Function() body) =>
    IOOverrides.runZoned(
      body,
      createDirectory: (path) => path == unlistable
          ? _UnlistableDirectory(path)
          : IOOverrides.runWithIOOverrides(() => .new(path), _NoOverrides()),
    );

final class _NoOverrides extends IOOverrides {}

final class _UnlistableDirectory implements Directory {
  _UnlistableDirectory(this.path);

  @override
  final String path;

  @override
  Uri get uri => .directory(path);

  @override
  String resolveSymbolicLinksSync() => path;

  @override
  Never listSync({bool recursive = false, bool followLinks = true}) =>
      throw FileSystemException('Directory listing failed', path);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
