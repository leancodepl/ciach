@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:ciach/src/finder.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/remove/remover.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/copy_tree.dart';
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
    expect(namesOf(result), {'usedByApp', 'deadEverywhere'});
  });

  test('an analysis root above the package counts its references', () async {
    final result = await run(analysisRoot: repo.path);

    expect(namesOf(result), {'deadEverywhere'});
  });

  test(
    'a scan of a directory in a package counts the uses in the whole '
    'package, but reports and removes only what is in the directory',
    () async {
      write('pkgs/core/lib/core.dart', '''
void usedInBin() {}
void usedInTest() {}
void usedInExample() {}
void dead() {}
''');
      const main = '''
import 'package:core/core.dart';

void main() => usedInBin();
void deadInBin() {}
''';
      write('pkgs/core/bin/main.dart', main);
      write('pkgs/core/test/core_test.dart', '''
import 'package:core/core.dart';

void main() => usedInTest();
''');
      write('pkgs/core/example/main.dart', '''
import 'package:core/core.dart';

void main() => usedInExample();
''');
      final libPath = p.join(corePath, 'lib');

      final result = await Ciach(.new(rootPath: libPath)).run();
      removeDeclarations(result.unused, libPath);

      expect(
        {for (final finding in result.unused) (finding.filePath, finding.name)},
        {('core.dart', 'dead')},
      );
      expect(File(p.join(libPath, 'core.dart')).readAsStringSync(), '''
void usedInBin() {}
void usedInTest() {}
void usedInExample() {}
''');
      expect(
        File(p.join(corePath, 'bin', 'main.dart')).readAsStringSync(),
        main,
      );
    },
  );

  test('widening does not scan the sibling package', () async {
    final result = await run(analysisRoot: repo.path);

    // Only `core` is scanned, so paths stay relative to it.
    expect(result.filesScanned, 1);
    expect(result.unused.map((d) => d.filePath), everyElement('lib/core.dart'));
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

      expect(namesOf(result), {'deadEverywhere'});
    },
  );

  test(
    'the uses in the dot directories of the package count when a directory in it is scanned',
    () async {
      write('pkgs/core/.github/scripts/helpers.dart', '''
void usedInGenerated() {}
void usedInIgnored() {}
void deadHelper() {}
''');
      write('pkgs/core/.github/scripts/run.g.dart', '''
import 'package:core/core.dart';
import 'helpers.dart';

void main() {
  usedByApp();
  usedInGenerated();
}
''');
      write('pkgs/core/.github/scripts/ignored.dart', '''
// ciach:ignore-file
import 'helpers.dart';

void main() => usedInIgnored();
''');

      Future<Set<String>> scan(String directory) async => namesOf(
        await Ciach(.new(rootPath: p.join(corePath, directory))).run(),
      );

      expect(await scan('lib'), {'deadEverywhere'});
      expect(await scan('.github'), {'deadHelper'});
      expect(await scan('.github/scripts'), {'deadHelper'});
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

      expect(namesOf(result), {'deadEverywhere', 'name'});
    });

    test('a scan of the worktree counts its own uses', () async {
      final root = p.join(repo.path, worktree);
      final result = await Ciach(
        .new(rootPath: p.join(root, 'pkgs', 'core'), analysisRootPath: root),
      ).run();

      expect(namesOf(result), {'deadEverywhere'});
    });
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

  test(
    'a directory under a given analysis root that cannot be listed stops the scan',
    () {
      final scan = withUnlistable(
        repo.path,
        () => run(analysisRoot: repo.path),
      );

      expect(
        scan,
        throwsA(
          isA<FileSystemException>().having((e) => e.path, 'path', repo.path),
        ),
      );
    },
  );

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

      expect(removal.keptFiles.single.filePath, 'lib/exported.dart');
      expect(removal.keptFiles.single.namedIn, ['pkgs/app/lib/barrel.dart']);
      expect(File(p.join(corePath, 'lib', 'exported.dart')).existsSync(), true);
      expect(removal.deletedFiles.map((d) => d.filePath), [
        'lib/own.dart',
        'lib/barrel.dart',
      ]);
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

    expect(removal.keptFiles.map((k) => k.filePath), ['lib/a.dart']);
    expect(removal.deletedFiles.single.filePath, 'lib/b.dart');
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

    expect(
      File(p.join(repo.path, 'build/lib/barrel.dart')).readAsStringSync(),
      'void f() {}\n',
    );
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
            'Analyzing within $workspace: references outside the scanned path count.',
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

          expect(problemsOf(result), [
            (summary: usesNotCounted, path: '../app/bin/m.dart'),
          ]);
          expect(namesOf(result), {'A', 'Dead'});
        }
      },
    );

    test('a scanned file that cannot be read is listed once', () async {
      File(
        p.join(workspace, 'core', 'lib', 'b.dart'),
      ).writeAsBytesSync(latin1.encode('// é'));

      final result = await runCore();

      expect(problemsOf(result), [
        (summary: usesNotCounted, path: 'lib/b.dart'),
      ]);
    });

    test(
      'a directory outside the scanned member that cannot be listed is listed as a problem',
      () async {
        final result = await withUnlistable(workspace, runCore);

        expect(problemsOf(result), [(summary: usesNotCounted, path: '..')]);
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

        expect(namesOf(result), {'Dead', 'Gone'});
        expect(removal.keptFiles.single.filePath, 'lib/gone.dart');
        expect(removal.keptFiles.single.namedIn, ['app/lib/barrel.dart']);
        expect(removal.deletedFiles, isEmpty);

        final narrow = removeDeclarations(
          const [],
          core,
          analysisRootPath: core,
          emptyFiles: const ['lib/gone.dart'],
        );

        expect(narrow.deletedFiles.single.filePath, 'lib/gone.dart');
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
