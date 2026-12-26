import 'dart:convert';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/workspace/analysis_options.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/package_config.dart';
import '../support/temp_dir.dart';

void main() {
  late Directory root;

  void write(String path, String contents) => root.write(path, contents);

  String path(String relative) => p.normalize(p.join(root.path, relative));

  /// Returns the decoded options that replace those of each file, by its path
  /// relative to [root], in an analysis of [scanned].
  Map<String, Object?> rewrittenIn(String scanned) => {
    for (final MapEntry(key: file, value: contents)
        in analysisOptionsWithoutLints(path(scanned)).entries)
      relativePosix(file, root.path): jsonDecode(contents),
  };

  setUp(() => root = createTempDir());

  test('drops lint rules and analyzer plugins, keeping the rest', () {
    write('analysis_options.yaml', '''
include: package:lints/recommended.yaml
analyzer:
  exclude:
    - "**.g.dart"
  enable-experiment:
    - macros
  errors:
    todo: ignore
  plugins:
    - custom_lint
linter:
  rules:
    - avoid_print
plugins:
  app_lint:
    path: packages/app_lint
''');

    check(rewrittenIn('.')).deepEquals({
      'analysis_options.yaml': {
        'include': 'package:lints/recommended.yaml',
        'analyzer': {
          'exclude': ['**.g.dart'],
          'enable-experiment': ['macros'],
          'errors': {'todo': 'ignore'},
        },
      },
    });
  });

  test('does not follow a link to a directory', () {
    write('outside/analysis_options.yaml', 'linter: {rules: [avoid_print]}\n');
    Link(path('app/shared')).createSync(path('outside'), recursive: true);

    check(rewrittenIn('app')).isEmpty;
  });

  test('leaves out a file with nothing to drop', () {
    write('analysis_options.yaml', '''
analyzer:
  exclude:
    - "**.g.dart"
''');

    check(rewrittenIn('.')).isEmpty;
  });

  test('rewrites the files a relative include names', () {
    write('analysis_options.yaml', 'include: shared/base.yaml\n');
    write('shared/base.yaml', '''
include: strict.yaml
linter:
  rules:
    - avoid_print
''');
    write('shared/strict.yaml', '''
analyzer:
  language:
    strict-casts: true
linter:
  rules:
    - prefer_final_locals
''');

    check(rewrittenIn('.')).deepEquals({
      'shared/base.yaml': {'include': 'strict.yaml'},
      'shared/strict.yaml': {
        'analyzer': {
          'language': {'strict-casts': true},
        },
      },
    });
  });

  test("resolves a package: include through the project's packages", () {
    write(
      'app/.dart_tool/package_config.json',
      packageConfig({'app': '.', 'lints': '../lints'}),
    );
    write('app/analysis_options.yaml', '''
include:
  - package:lints/recommended.yaml
''');
    write('lints/lib/recommended.yaml', '''
include: package:lints/core.yaml
linter:
  rules:
    - avoid_print
''');
    write('lints/lib/core.yaml', '''
linter:
  rules:
    - prefer_final_locals
''');

    check(
      rewrittenIn('app').keys,
    ).unorderedEquals({'lints/lib/recommended.yaml', 'lints/lib/core.yaml'});
  });

  test(
    'finds the analysis options of nested packages, not of skipped dirs',
    () {
      const options = '''
linter:
  rules:
    - avoid_print
''';
      write('analysis_options.yaml', options);
      write('packages/core/analysis_options.yaml', options);
      write('build/analysis_options.yaml', options);
      write('.dart_tool/analysis_options.yaml', options);

      check(rewrittenIn('.').keys).unorderedEquals({
        'analysis_options.yaml',
        'packages/core/analysis_options.yaml',
      });
    },
  );

  test('skips a file that does not parse, and an include it cannot find', () {
    write('analysis_options.yaml', 'include: missing.yaml\nlinter: [\n');
    write('packages/core/analysis_options.yaml', '''
include: package:unknown/options.yaml
plugins:
  app_lint:
    path: ../app_lint
''');

    check(
      rewrittenIn('.').keys,
    ).deepEquals(['packages/core/analysis_options.yaml']);
  });
}
