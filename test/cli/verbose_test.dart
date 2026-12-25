import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/cli/args.dart';
import 'package:ciach/src/cli/ci.dart';
import 'package:ciach/src/cli/config.dart';
import 'package:ciach/src/cli/options.dart';
import 'package:ciach/src/cli/verbose.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/temp_dir.dart';

void main() {
  group('describeConfigSource', () {
    test('names the file it read and every option it set', () {
      final lines = describeConfigSource(
        .parse(
          '''
public: false
exclude: ['test/**']
entry-points: [{name: bootstrap}, {name: registerWith, glob: [lib/**, bin/**]}]''',
          origin: '/c.yaml',
        ),
        projectDir: '/pkg',
      );

      check(lines).deepEquals([
        'Read config from /c.yaml.',
        '  It sets 3 options:',
        '    public: false',
        '    exclude: test/**',
        '    entry-points: {name: bootstrap}, {name: registerWith, glob: lib/**, bin/**}',
      ]);
    });

    test('says so when the file it read is empty', () {
      final lines = describeConfigSource(
        .parse('# nothing\n', origin: '/pkg/ciach.yaml'),
        projectDir: '/pkg',
      );

      check(lines).deepEquals([
        'Read config from /pkg/ciach.yaml.',
        Condition.it<Object?>()..isA<String>().contains('It sets nothing'),
      ]);
    });

    test('names the directory it searched when nothing was found', () {
      final lines = describeConfigSource(
        const .empty(),
        projectDir: 'packages/app',
      );

      check(lines).single
        ..contains('No ciach.yaml in packages/app')
        ..contains('defaults');
    });

    test('names the file it skipped for --no-config', () {
      final dir = createTempDir();
      File(p.join(dir.path, configFileName)).writeAsStringSync('public: false');

      final lines = describeConfigSource(
        .load(projectDir: dir.path, ignore: true),
        projectDir: dir.path,
      );

      check(lines).deepEquals([
        'Ignoring the config file ${p.join(dir.path, 'ciach.yaml')} (--no-config).',
      ]);
    });

    test('says --no-config changed nothing when there was no file', () {
      final dir = createTempDir();

      final lines = describeConfigSource(
        .load(projectDir: dir.path, ignore: true),
        projectDir: dir.path,
      );

      check(lines).single
        ..contains('--no-config')
        ..contains('no ciach.yaml in ${dir.path}');
    });
  });

  group('describeCi', () {
    List<String> describe(List<String> arguments, {CiRunner? detected}) {
      final resolved = resolveOptions(
        resolveConfiguration(arguments, const .empty()),
        progressDefault: false,
        detectedCi: detected,
      );
      return describeCi(resolved, detected: detected);
    }

    test('says nothing for a plain local run', () {
      check(describe(const [])).isEmpty;
    });

    test('names the service, its variable and the defaults it changes', () {
      check(describe(const [], detected: .githubActions)).deepEquals([
        'On GitHub Actions (GITHUB_ACTIONS is set): --set-exit-if-changed defaults to on, --verbose to on, progress to off, --format to github.',
      ]);
      check(describe(const [], detected: .jenkins)).deepEquals([
        'On Jenkins (JENKINS_URL is set): --set-exit-if-changed defaults to on, --verbose to on, progress to off.',
      ]);
    });

    test('credits --ci when nothing was detected', () {
      check(describe(const ['--ci'])).deepEquals([
        'On CI (--ci): --set-exit-if-changed defaults to on, --verbose to on, progress to off.',
      ]);
      // The variable is the better explanation when both apply.
      check(
        describe(const ['--ci'], detected: .circle),
      ).single.contains('On CircleCI (CIRCLECI is set)');
    });

    test('names the variable --no-ci overruled', () {
      check(describe(const ['--no-ci'], detected: .gitlab)).deepEquals([
        'Treating the run as local (--no-ci), although GITLAB_CI is set.',
      ]);
    });
  });

  group('describeSettings', () {
    List<String> describe([
      List<String> arguments = const [],
      CiRunner? detectedCi,
    ]) {
      final configuration = resolveConfiguration(arguments, const .empty());
      final resolved = resolveOptions(
        configuration,
        progressDefault: false,
        detectedCi: detectedCi,
      );
      return describeSettings(
        configuration,
        resolved,
        resolved.finderOptions(),
        analysisRoot: '/repo',
        dartExecutable: '/sdk/bin/dart',
      );
    }

    test('lists every setting the run uses, under one key per option', () {
      final lines = describe();

      check(lines.first).equals('Settings for this run:');
      final keys = lines.skip(1).map((l) => l.trim().split(':').first).toSet();
      // `path` stands in for the positional argument, as in the config file.
      check(keys).deepEquals(configKeys);
    });

    test('reports the resolved values, not the raw arguments', () {
      final lines = describe(const [
        '--no-public',
        '-e',
        'test/**',
        '-j',
        '4',
        '/pkg',
      ]);

      check(lines)
        ..contains('  path: /pkg (command line)')
        ..contains('  public: false (command line)')
        ..contains('  exclude: test/** (command line)')
        ..contains('  concurrency: 4 (command line)')
        ..contains('  dart: /sdk/bin/dart (auto-detected)');
    });

    test(
      'shows the analysis root of the run and the color that the command line set',
      () {
        final lines = describe(const [
          '--analysis-root',
          '/repo',
          '--no-color',
          '/repo/pkg',
        ]);

        check(lines)
          ..contains('  analysis-root: /repo (command line)')
          ..contains('  color: false (command line)');
      },
    );

    test('names the layer each value came from', () {
      final configuration = resolveConfiguration(
        const ['--no-public', '--no-project-config'],
        .parse('''
format: json
remove: true
entry-points: [{name: registerWith, glob: lib/**}]
range-comments: [{start: a, end: b}]''', origin: 'c.yaml'),
      );
      final resolved = resolveOptions(
        configuration,
        progressDefault: false,
        detectedCi: null,
      );
      final lines = describeSettings(
        configuration,
        resolved,
        resolved.finderOptions(),
        analysisRoot: '/repo',
        dartExecutable: '/sdk/bin/dart',
      );

      check(lines)
        ..contains('  public: false (command line)')
        ..contains('  format: json (config file)')
        ..contains('  remove: true (config file)')
        ..contains('  entry-points: registerWith in lib/** (config file)')
        ..contains('  range-comments: `// a` to `// b` (config file)')
        ..contains('  concurrency: 16 (default)')
        ..contains('  color: auto (auto-detected)');
    });

    test('shows the CI defaults as detected, and the service as ci', () {
      final local = describe();
      check(local)
        ..contains('  ci: false (auto-detected)')
        ..contains('  set-exit-if-changed: false (auto-detected)')
        ..contains('  format: text (auto-detected)');

      final onCi = describe(const [], .githubActions);
      check(onCi)
        ..contains('  ci: true (auto-detected)')
        ..contains('  set-exit-if-changed: true (auto-detected)')
        ..contains('  format: github (auto-detected)')
        ..contains('  verbose: true (auto-detected)')
        ..contains('  progress: false (auto-detected)');

      check(describe(const ['--ci'])).contains('  ci: true (command line)');
    });

    test('adds what the project config declares, named as such', () {
      final package = createTempDir();
      File(
        p.join(package.path, 'pubspec.yaml'),
      ).writeAsStringSync('name: server\ndependencies: {serverpod: any}\n');
      File(p.join(package.path, 'l10n.yaml')).writeAsStringSync('');

      final lines = describe([package.path, '--generated-glob', 'gen/**']);

      check(lines)
        ..contains(
          '  generated-glob: gen/** (command line); lib/l10n/app_localizations_*.dart (project config)',
        )
        ..contains(
          '  entry-points: (none) (default); public methods of `Endpoint` subtypes (project config)',
        );
    });

    test('marks an empty list rather than printing nothing', () {
      final lines = describe(const ['--no-project-config']);

      check(lines)
        ..contains('  exclude: (none) (default)')
        ..contains('  include: (none) (default)')
        ..contains('  also: (none) (default)')
        ..contains('  generated-glob: (none) (default)')
        ..contains('  entry-points: (none) (default)');
    });

    test('lists the kinds, all of them by default', () {
      final kinds = describe()
          .singleWhere((l) => l.startsWith('  kinds:'))
          .replaceFirst('  kinds: ', '')
          .replaceFirst(' (default)', '')
          .split(', ');

      // Two aliases can map to one kind, so labels can be fewer.
      check(kinds).length.equals(FinderOptions.defaultKinds.length);
      check(
        describe(const [
          '-k',
          'class,method',
        ]).singleWhere((l) => l.startsWith('  kinds:')),
      ).equals('  kinds: class, method (command line)');
    });
  });
}
