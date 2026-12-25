import 'dart:convert';
import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/workspace/analysis_options.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/package_config.dart';
import '../support/temp_dir.dart';

void main() {
  late Directory root;

  void write(String path, String contents) => root.write(path, contents);

  String path(String relative) => p.normalize(p.join(root.path, relative));

  Map<String, Object?> decoded(
    Map<String, String> rewritten,
    String relative,
  ) => jsonDecode(rewritten[path(relative)]!) as Map<String, Object?>;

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

    check(
      decoded(analysisOptionsWithoutLints(root.path), 'analysis_options.yaml'),
    ).deepEquals({
      'include': 'package:lints/recommended.yaml',
      'analyzer': {
        'exclude': ['**.g.dart'],
        'enable-experiment': ['macros'],
        'errors': {'todo': 'ignore'},
      },
    });
  });

  test('does not follow a link to a directory', () {
    write('outside/analysis_options.yaml', 'linter: {rules: [avoid_print]}\n');
    Directory(p.join(root.path, 'app')).createSync();
    Link(p.join(root.path, 'app', 'shared')).createSync(path('outside'));

    check(analysisOptionsWithoutLints(path('app'))).isEmpty;
  });

  test('leaves out a file with nothing to drop', () {
    write('analysis_options.yaml', '''
analyzer:
  exclude:
    - "**.g.dart"
''');

    check(analysisOptionsWithoutLints(root.path)).isEmpty;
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

    final rewritten = analysisOptionsWithoutLints(root.path);

    check(
      rewritten.keys,
    ).unorderedEquals({path('shared/base.yaml'), path('shared/strict.yaml')});
    check(
      decoded(rewritten, 'shared/base.yaml'),
    ).deepEquals({'include': 'strict.yaml'});
    check(decoded(rewritten, 'shared/strict.yaml')).deepEquals({
      'analyzer': {
        'language': {'strict-casts': true},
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

    check(analysisOptionsWithoutLints(path('app')).keys).unorderedEquals({
      path('lints/lib/recommended.yaml'),
      path('lints/lib/core.yaml'),
    });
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

      check(analysisOptionsWithoutLints(root.path).keys).unorderedEquals({
        path('analysis_options.yaml'),
        path('packages/core/analysis_options.yaml'),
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
      analysisOptionsWithoutLints(root.path).keys,
    ).unorderedEquals({path('packages/core/analysis_options.yaml')});
  });
}
