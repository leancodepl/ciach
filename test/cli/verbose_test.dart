import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:ciach/src/cli/args.dart';
import 'package:ciach/src/cli/ci.dart';
import 'package:ciach/src/cli/config.dart';
import 'package:ciach/src/cli/options.dart';
import 'package:ciach/src/cli/verbose.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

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

      expect(lines, [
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

      expect(lines, [
        'Read config from /pkg/ciach.yaml.',
        contains('It sets nothing'),
      ]);
    });

    test('names the directory it searched when nothing was found', () {
      final lines = describeConfigSource(
        const .empty(),
        projectDir: 'packages/app',
      );

      expect(lines, [
        allOf(contains('No ciach.yaml in packages/app'), contains('defaults')),
      ]);
    });

    test('names the file it skipped for --no-config', () {
      final dir = Directory.systemTemp.createTempSync('ciach_verbose_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      File(p.join(dir.path, configFileName)).writeAsStringSync('public: false');

      final lines = describeConfigSource(
        .load(projectDir: dir.path, ignore: true),
        projectDir: dir.path,
      );

      expect(lines, [
        'Ignoring the config file ${p.join(dir.path, 'ciach.yaml')} (--no-config).',
      ]);
    });

    test('says --no-config changed nothing when there was no file', () {
      final dir = Directory.systemTemp.createTempSync('ciach_verbose_test_');
      addTearDown(() => dir.deleteSync(recursive: true));

      final lines = describeConfigSource(
        .load(projectDir: dir.path, ignore: true),
        projectDir: dir.path,
      );

      expect(lines, [
        allOf(
          contains('--no-config'),
          contains('no ciach.yaml in ${dir.path}'),
        ),
      ]);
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
      expect(describe(const []), isEmpty);
    });

    test('names the service, its variable and the defaults it changes', () {
      expect(describe(const [], detected: .githubActions), [
        'On GitHub Actions (GITHUB_ACTIONS is set): --set-exit-if-changed defaults to on, --verbose to on, progress to off, --format to github.',
      ]);
      expect(describe(const [], detected: .jenkins), [
        'On Jenkins (JENKINS_URL is set): --set-exit-if-changed defaults to on, --verbose to on, progress to off.',
      ]);
    });

    test('credits --ci when nothing was detected', () {
      expect(describe(const ['--ci']), [
        'On CI (--ci): --set-exit-if-changed defaults to on, --verbose to on, progress to off.',
      ]);
      // The variable is the better explanation when both apply.
      expect(describe(const ['--ci'], detected: .circle), [
        contains('On CircleCI (CIRCLECI is set)'),
      ]);
    });

    test('names the variable --no-ci overruled', () {
      expect(describe(const ['--no-ci'], detected: .gitlab), [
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

      expect(lines.first, 'Settings for this run:');
      final keys = lines.skip(1).map((l) => l.trim().split(':').first).toSet();
      // `path` stands in for the positional argument, as in the config file.
      expect(keys, configKeys);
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

      expect(lines, containsAll(<String>['  path: /pkg (command line)']));
      expect(lines, contains('  public: false (command line)'));
      expect(lines, contains('  exclude: test/** (command line)'));
      expect(lines, contains('  concurrency: 4 (command line)'));
      expect(lines, contains('  dart: /sdk/bin/dart (auto-detected)'));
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

        expect(lines, contains('  analysis-root: /repo (command line)'));
        expect(lines, contains('  color: false (command line)'));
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

      expect(lines, contains('  public: false (command line)'));
      expect(lines, contains('  format: json (config file)'));
      expect(lines, contains('  remove: true (config file)'));
      expect(
        lines,
        contains('  entry-points: registerWith in lib/** (config file)'),
      );
      expect(
        lines,
        contains('  range-comments: `// a` to `// b` (config file)'),
      );
      expect(lines, contains('  concurrency: 16 (default)'));
      expect(lines, contains('  color: auto (auto-detected)'));
    });

    test('shows the CI defaults as detected, and the service as ci', () {
      final local = describe();
      expect(local, contains('  ci: false (auto-detected)'));
      expect(local, contains('  set-exit-if-changed: false (auto-detected)'));
      expect(local, contains('  format: text (auto-detected)'));

      final onCi = describe(const [], .githubActions);
      expect(onCi, contains('  ci: true (auto-detected)'));
      expect(onCi, contains('  set-exit-if-changed: true (auto-detected)'));
      expect(onCi, contains('  format: github (auto-detected)'));
      expect(onCi, contains('  verbose: true (auto-detected)'));
      expect(onCi, contains('  progress: false (auto-detected)'));

      expect(describe(const ['--ci']), contains('  ci: true (command line)'));
    });

    test('adds what the project config declares, named as such', () {
      final package = Directory.systemTemp.createTempSync('ciach_verbose_');
      addTearDown(() => package.deleteSync(recursive: true));
      File(
        p.join(package.path, 'pubspec.yaml'),
      ).writeAsStringSync('name: server\ndependencies: {serverpod: any}\n');
      File(p.join(package.path, 'l10n.yaml')).writeAsStringSync('');

      final lines = describe([package.path, '--generated-glob', 'gen/**']);

      expect(
        lines,
        contains(
          '  generated-glob: gen/** (command line); lib/l10n/app_localizations_*.dart (project config)',
        ),
      );
      expect(
        lines,
        contains(
          '  entry-points: (none) (default); public methods of `Endpoint` subtypes (project config)',
        ),
      );
    });

    test('marks an empty list rather than printing nothing', () {
      final lines = describe(const ['--no-project-config']);

      expect(lines, contains('  exclude: (none) (default)'));
      expect(lines, contains('  include: (none) (default)'));
      expect(lines, contains('  also: (none) (default)'));
      expect(lines, contains('  generated-glob: (none) (default)'));
      expect(lines, contains('  entry-points: (none) (default)'));
    });

    test('lists the kinds, all of them by default', () {
      final kinds = describe()
          .singleWhere((l) => l.startsWith('  kinds:'))
          .replaceFirst('  kinds: ', '')
          .replaceFirst(' (default)', '')
          .split(', ');

      // Two aliases can map to one kind, so labels can be fewer.
      expect(kinds, hasLength(FinderOptions.defaultKinds.length));
      expect(
        describe(const [
          '-k',
          'class,method',
        ]).singleWhere((l) => l.startsWith('  kinds:')),
        '  kinds: class, method (command line)',
      );
    });
  });
}
