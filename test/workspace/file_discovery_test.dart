import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/conventions/gen_l10n.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/workspace/file_discovery.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/temp_dir.dart';

void main() {
  late Directory tempDir;

  setUp(() => tempDir = createTempDir());

  /// Returns the files that a scan of [root] finds, by their POSIX paths
  /// relative to [tempDir].
  DiscoveredDartFiles discover({
    String root = '.',
    List<String> include = const [],
    List<String> exclude = const [],
    List<String> additionalGenerated = const [],
    bool includeGenerated = false,
    List<Translations> translations = const [],
    String? globRoot,
  }) {
    final result = discoverDartFilesSplit(
      .new(
        rootPath: p.join(tempDir.path, root),
        globRootPath: globRoot?.let((root) => p.join(tempDir.path, root)),
        includeGlobs: include,
        excludeGlobs: exclude,
        additionalGeneratedGlobs: additionalGenerated,
        includeGenerated: includeGenerated,
        translations: translations,
      ),
    );
    List<String> relative(List<String> paths) => [
      for (final path in paths) relativePosix(path, tempDir.path),
    ];
    return (
      candidates: relative(result.candidates),
      warmOnly: relative(result.warmOnly),
      ignored: relative(result.ignored),
      inDotDirs: relative(result.inDotDirs),
    );
  }

  test('opens a generated file but does not scan it', () {
    tempDir
      ..write('lib/model.dart', 'class Model {}')
      ..write('lib/model.g.dart', '// generated\nclass ModelGen {}')
      ..write(
        'lib/mapper.dart',
        '// GENERATED CODE - DO NOT MODIFY BY HAND\nclass Mapper {}',
      );

    check(discover())
      ..candidates.deepEquals(['lib/model.dart'])
      ..warmOnly.deepEquals(['lib/mapper.dart', 'lib/model.g.dart']);
  });

  test('lists each set of files in path order', () {
    for (final name in ['c', 'a', 'b']) {
      tempDir
        ..write('lib/$name.dart', 'class C {}')
        ..write('lib/$name.g.dart', 'class G {}')
        ..write('lib/${name}_ignored.dart', '// ciach:ignore-file\n');
    }

    final result = discover();

    for (final files in [result.candidates, result.warmOnly, result.ignored]) {
      check(files).deepEquals(files.sorted());
    }
  });

  test('does not follow a link to a directory', () {
    tempDir
      ..write('outside/lib/linked.dart', 'class Linked {}')
      ..write('lib/model.dart', 'class Model {}');
    Link(
      p.join(tempDir.path, 'lib', 'shared'),
    ).createSync(p.join(tempDir.path, 'outside', 'lib'));

    check(
      discover(include: ['lib/**']),
    ).candidates.deepEquals(['lib/model.dart']);
  });

  test('a file marked ciach:ignore-file is opened but not scanned', () {
    tempDir
      ..write('lib/model.dart', 'class Model {}')
      ..write('lib/catalog.dart', '// ciach:ignore-file\nclass Catalog {}\n')
      ..write('lib/excluded.dart', '// ciach:ignore-file\nclass Excluded {}\n');

    check(discover(exclude: ['lib/excluded.dart']))
      ..candidates.deepEquals(['lib/model.dart'])
      ..warmOnly.deepEquals(['lib/catalog.dart'])
      ..ignored.deepEquals(['lib/catalog.dart']);
  });

  test('opens a generated file that no include glob matches', () {
    tempDir
      ..write('lib/model.dart', 'class Model {}')
      ..write('lib/other.dart', 'class Other {}')
      ..write('lib/model.g.dart', '// generated\nclass ModelGen {}');

    check(discover(include: ['lib/model.dart']))
      ..candidates.deepEquals(['lib/model.dart'])
      ..warmOnly.deepEquals(['lib/model.g.dart']);
  });

  test('scans a generated file with `includeGenerated`', () {
    tempDir
      ..write('lib/model.dart', 'class Model {}')
      ..write('lib/model.g.dart', '// generated\nclass ModelGen {}');

    check(discover(includeGenerated: true))
      ..candidates.deepEquals(['lib/model.dart', 'lib/model.g.dart'])
      ..warmOnly.isEmpty;
  });

  test('scans the files of `translations` that look generated', () {
    tempDir
      ..write('lib/a/strings.gen.dart', 'abstract class Strings {}')
      ..write('lib/a/strings_en.gen.dart', 'class StringsEn {}')
      ..write(
        'lib/b/strings.dart',
        '// GENERATED CODE - DO NOT MODIFY BY HAND\nabstract class Strings {}',
      );
    const templates = ['lib/a/strings.gen.dart', 'lib/b/strings.dart'];
    final translations = [
      for (final dartFile in templates) (dartFile: dartFile, arbFile: 'en.arb'),
    ];

    check(discover(translations: translations))
      ..candidates.deepEquals(templates)
      ..warmOnly.deepEquals(['lib/a/strings_en.gen.dart']);
  });

  test('does not scan a file of `translations` that a glob matches', () {
    tempDir.write('lib/strings.dart', 'abstract class Strings {}');

    check(
        discover(
          translations: [(dartFile: 'lib/strings.dart', arbFile: 'en.arb')],
          additionalGenerated: ['lib/**'],
        ),
      )
      ..candidates.isEmpty
      ..warmOnly.deepEquals(['lib/strings.dart']);
  });

  test('a file that `flutterfire configure` wrote is generated', () {
    tempDir
      ..write('lib/model.dart', 'class Model {}')
      ..write('lib/firebase_options_prod.dart', '''
// File generated by FlutterFire CLI.
// ignore_for_file: type=lint
class DefaultFirebaseOptions {}
''');

    check(discover())
      ..candidates.deepEquals(['lib/model.dart'])
      ..warmOnly.deepEquals(['lib/firebase_options_prod.dart']);
  });

  test(
    'a file that `additionalGeneratedGlobs` matches is opened but not scanned, unlike an excluded one',
    () {
      tempDir
        ..write('lib/model.dart', 'class Model {}')
        ..write('lib/l10n/l10n.dart', 'abstract class AppLocalizations {}')
        ..write('lib/l10n/l10n_pl.dart', 'class AppLocalizationsPl {}')
        // Its name ends like a gen-l10n file's, but it is hand-written.
        ..write('lib/src/status_l10n.dart', 'String status() => "";');
      const handWritten = ['lib/model.dart', 'lib/src/status_l10n.dart'];
      const localizations = ['lib/l10n/l10n.dart', 'lib/l10n/l10n_pl.dart'];

      check(discover(additionalGenerated: ['lib/l10n/**']))
        ..candidates.deepEquals(handWritten)
        ..warmOnly.deepEquals(localizations);
      check(discover(exclude: ['lib/l10n/**']))
        ..candidates.deepEquals(handWritten)
        ..warmOnly.isEmpty;
      check(
          discover(
            additionalGenerated: ['lib/l10n/**'],
            includeGenerated: true,
          ),
        )
        ..candidates.deepEquals([...localizations, ...handWritten])
        ..warmOnly.isEmpty;
    },
  );

  test('files in skipped directories are neither scanned nor opened', () {
    tempDir
      ..write('lib/model.dart', 'class Model {}')
      ..write('build/gen.g.dart', '// generated\nclass Gen {}')
      ..write('.dart_tool/tool.g.dart', '// generated\nclass Tool {}')
      ..write('.widget_preview/lib/main.dart', 'void main() {}');

    check(discover())
      ..candidates.deepEquals(['lib/model.dart'])
      ..warmOnly.isEmpty;
  });

  group('in a directory whose name starts with a dot', () {
    const worktree = '.claude/worktrees/fix';

    setUp(
      () => tempDir
        ..write('lib/a.dart', 'class A {}')
        ..write('.github/scripts/check.dart', 'void main() {}')
        ..write('$worktree/.git', 'gitdir: ../../../.git/worktrees/fix')
        ..write('$worktree/lib/a.dart', 'class A {}'),
    );

    test('a file is opened but not scanned, and a worktree is skipped', () {
      check(discover())
        ..candidates.deepEquals(['lib/a.dart'])
        ..warmOnly.deepEquals(['.github/scripts/check.dart'])
        ..inDotDirs.deepEquals(['.github/scripts/check.dart']);
    });

    test('a generated file is opened when an include glob names it', () {
      tempDir.write('.github/scripts/check.g.dart', '');

      check(
        discover(include: ['.github/**']),
      ).inDotDirs.deepEquals(['.github/scripts/check.g.dart']);
    });

    test('a submodule is opened', () {
      tempDir
        ..write(
          '.github/worktrees/sub/.git',
          'gitdir: ../../../.git/modules/.github/worktrees/sub',
        )
        ..write('.github/worktrees/sub/tool.dart', 'void main() {}');

      check(discover()).inDotDirs.contains('.github/worktrees/sub/tool.dart');
    });

    test('a file is scanned when an include glob names the directory', () {
      const script = '.github/scripts/check.dart';
      // Whether the script is scanned, and the files that are only opened.
      const scanned = [true, <String>[]];
      const onlyOpened = [
        false,
        [script],
      ];
      const expected = {
        '.github/**': scanned,
        '{lib,.github}/**': scanned,
        '{lib/**,.github/**}': scanned,
        '**': onlyOpened,
        '**/*{.g,.dart}': onlyOpened,
        '**/scripts/**': onlyOpened,
      };
      check({
        for (final glob in expected.keys)
          glob: discover(include: [glob]).let(
            (files) => [files.candidates.contains(script), files.inDotDirs],
          ),
      }).deepEquals(expected);
    });

    test('an excluded file is not opened', () {
      check(discover(exclude: ['.github/**'])).warmOnly.isEmpty;
    });

    test('a worktree is scanned when it is the root', () {
      check(
        discover(root: worktree),
      ).candidates.deepEquals(['$worktree/lib/a.dart']);
    });
  });

  test('`isGeneratedBanner` recognizes how each generator words it', () {
    const banners = [
      '// GENERATED CODE - DO NOT MODIFY BY HAND\n',
      '''
// dart format width=80
// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
''',
      '''
//
//  Generated code. Do not modify.
//  source: a.proto
''',
      '// This is a generated file - do not edit.\n',
      '/* AUTOMATICALLY GENERATED CODE DO NOT MODIFY */\n/*   To generate run: "serverpod generate"    */\n',
      '// Autogenerated from Pigeon (v22.4.0), do not edit directly.\n',
      '// AUTO GENERATED FILE, DO NOT EDIT.\n',
      '''
// Mocks generated by Mockito 5.4.4 from annotations
// in app/test/a_test.dart.
// Do not manually edit this file.
''',
      '''
/*
 * This file is automatically generated,
 * so please do not edit it.
 */
''',
      '// Code generated by tool. DO NOT EDIT.\n',
      "// Generated file, don't edit.\n",
      '// Generated file, don’t edit.\n',
    ];
    check({
      for (final banner in banners)
        banner: isGeneratedBanner('${banner}class A {}\n'),
    }).deepEquals({for (final banner in banners) banner: true});
  });

  test('`isGeneratedBanner` reads only the leading non-doc comments', () {
    const sources = [
      'class A {}\n// GENERATED CODE. DO NOT EDIT.\n',
      '/// Do not edit the generated files under lib/gen.\nlibrary;\n',
      '// Copyright 2026. Do not redistribute.\nclass A {}\n',
      "const s = 'Generated code. Do not modify.';\n",
      '// Generated files go to lib/gen.\nclass A {}\n',
    ];
    check({
      for (final source in sources) source: isGeneratedBanner(source),
    }).deepEquals({for (final source in sources) source: false});
  });

  test('`**` in a scan of a dot directory does not name the ones in it', () {
    tempDir
      ..write('.github/a.dart', '')
      ..write('.github/.cache/b.dart', '');

    const expected = {
      '.github/**': ['.github/a.dart'],
      '.github/.cache/**': ['.github/.cache/b.dart'],
    };
    check({
      for (final glob in expected.keys)
        glob: discover(
          root: '.github',
          globRoot: '.',
          include: [glob],
        ).candidates,
    }).deepEquals(expected);
  });
}

extension on Subject<DiscoveredDartFiles> {
  Subject<List<String>> get candidates =>
      has('candidates', (r) => r.candidates);
  Subject<List<String>> get warmOnly => has('warmOnly', (r) => r.warmOnly);
  Subject<List<String>> get ignored => has('ignored', (r) => r.ignored);
  Subject<List<String>> get inDotDirs => has('inDotDirs', (r) => r.inDotDirs);
}
