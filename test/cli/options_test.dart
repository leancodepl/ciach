/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/cli/ci.dart';
import 'package:ciach/src/cli/options.dart';
import 'package:config/config.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/temp_dir.dart';

void main() {
  /// Resolves [arguments] over a config file that contains [config]. The other
  /// parameters stand for the terminal and the CI service of the run, so that no
  /// test depends on those that it runs in.
  ResolvedOptions resolve(
    List<String> arguments, {
    String config = '',
    bool progressDefault = false,
    CiRunner? detectedCi,
  }) => resolveOptions(
    resolveConfiguration(arguments, .parse(config, origin: 'ciach.yaml')),
    progressDefault: progressDefault,
    detectedCi: detectedCi,
  );

  /// Resolves what a config file that contains [source] sets.
  ResolvedOptions resolveFile(String source) =>
      resolve(const [], config: source);

  group('resolveOptions', () {
    test('reads every option of the config file', () {
      final resolved = resolveFile('''
path: packages/app
analysis-root: .
public: false
exported-packages: [packages/shared]
generated: true
project-config: false
unused-translations: false
also: [overrides, union-members, tojson]
transitive: false
set-exit-if-changed: true
remove: true
force: true
exclude:
  - 'test/**'
  - 'tool/**'
include:
  - 'lib/**'
generated-glob:
  - 'lib/l10n/**'
entry-points:
  - name: registerWith
    glob: 'lib/**_plugin.dart'
  - name: bootstrap
  - name: Harness.start
    glob: [test/a.dart, test/b.dart]
  - annotation: Story
    package: stories
    glob: 'lib/stories/**'
range-comments:
  - start: my-tool:off
    end: my-tool:on
kinds: [class, function]
format: github
color: true
progress: true
concurrency: 4
dart: /sdk/bin/dart
''');

      check(resolved)
        ..rootPath.equals('packages/app')
        ..analysisRootPath.equals('.')
        ..includePublic.isFalse
        // The globs are held relative to the package root, which is ciach's
        // here.
        ..exportedPackages.deepEquals(['packages/app/packages/shared'])
        ..includeGenerated.isTrue
        ..projectConfig.isFalse
        ..unusedTranslations.isFalse
        ..overrides.isTrue
        ..unusedUnionMembers.isTrue
        ..reportToJson.isTrue
        ..transitive.isFalse
        ..setExitIfChanged.isTrue
        ..remove.isTrue
        ..force.isTrue
        ..excludeGlobs.deepEquals([
          'packages/app/test/**',
          'packages/app/tool/**',
        ])
        ..includeGlobs.deepEquals(['packages/app/lib/**'])
        ..has('entryPoints', (r) => r.entryPoints.map((e) => '$e')).deepEquals([
          'registerWith in packages/app/lib/**_plugin.dart',
          'bootstrap in packages/app/**',
          'Harness.start in packages/app/test/a.dart or packages/app/test/b.dart',
          'declarations annotated with `@Story` from `package:stories` or a subtype of it in packages/app/lib/stories/**',
        ])
        ..has(
          'rangeComments',
          (r) => r.rangeComments.map((pair) => (pair.start, pair.end)),
        ).deepEquals([('my-tool:off', 'my-tool:on')])
        ..additionalGeneratedGlobs.deepEquals(['packages/app/lib/l10n/**'])
        ..kinds.deepEquals(<SymbolKind>{.class$, .function})
        ..format.equals('github')
        ..color.equals(true)
        ..showProgress.isTrue
        ..concurrency.equals(4)
        ..dartExecutable.equals('/sdk/bin/dart');
    });

    test('accepts a string where the config file may have a list', () {
      check(resolveFile("exclude: 'test/**'\nkinds: class,method"))
        ..excludeGlobs.deepEquals(['test/**'])
        ..kinds.deepEquals(<SymbolKind>{.class$, .method});
    });

    test('rejects an unknown or removed value under `also`', () {
      check(() => resolveFile('also: [override]'))
          .throws<UsageException>()
          .message
          .contains("Unknown value 'override' for `also`.");
      check(
        () => resolveFile('also: [overrides, operators]'),
      ).throws<UsageException>().message.contains(
        '`operators` under `also` was removed: operators are reported by default now, so drop it.',
      );
    });

    test('falls back to the built-in defaults with no config and no args', () {
      check(resolve(const []))
        ..rootPath.equals('.')
        ..includePublic.isTrue
        ..exportedPackages.isEmpty
        ..includeGenerated.isFalse
        ..projectConfig.isTrue
        ..unusedTranslations.isTrue
        ..overrides.isFalse
        ..unusedUnionMembers.isFalse
        ..reportToJson.isFalse
        ..transitive.isTrue
        ..setExitIfChanged.isFalse
        ..remove.isFalse
        ..force.isFalse
        ..includeGlobs.isEmpty
        ..excludeGlobs.isEmpty
        ..additionalGeneratedGlobs.isEmpty
        ..kinds.deepEquals(FinderOptions.defaultKinds)
        ..format.equals('text')
        ..verbose.isFalse
        ..concurrency.equals(16)
        ..dartExecutable.isNull;
    });

    test('command-line flags override the config', () {
      final resolved = resolve(
        const [
          '--public',
          '--no-generated',
          '--format',
          'github',
          '--color',
          '--progress',
          '--concurrency',
          '2',
          '--dart',
          '/other/dart',
          'packages/other',
        ],
        config: '''
path: packages/app
public: false
generated: true
format: json
color: false
progress: false
concurrency: 4
dart: /sdk/bin/dart
''',
      );

      check(resolved)
        ..rootPath.equals('packages/other')
        // Its default, which wins over the file only when it is given.
        ..includePublic.isTrue
        ..includeGenerated.isFalse
        ..format.equals('github')
        ..color.equals(true)
        ..showProgress.isTrue
        ..concurrency.equals(2)
        ..dartExecutable.equals('/other/dart');
    });

    test('a command-line list replaces the config list, not appends', () {
      check(
          resolve(const [
            '-e',
            'tool/**',
            '-k',
            'method',
          ], config: "exclude: ['test/**']\nkinds: [class]"),
        )
        ..excludeGlobs.deepEquals(['tool/**'])
        ..kinds.deepEquals(<SymbolKind>{.method});
    });

    test('collects the values of a repeated command-line option', () {
      final resolved = resolve(const [
        '-e',
        'test/**',
        '-e',
        'tool/**',
        '--generated-glob',
        'lib/l10n/**',
        '--generated-glob',
        'third_party/**',
        '--exported-packages',
        'packages/*',
      ]);

      check(resolved)
        ..excludeGlobs.deepEquals(['test/**', 'tool/**'])
        ..additionalGeneratedGlobs.deepEquals(['lib/l10n/**', 'third_party/**'])
        ..exportedPackages.deepEquals(['packages/*']);
    });

    test('auto-detected color and progress are the last resort', () {
      ({bool? color, bool progress}) resolved(
        List<String> arguments, {
        String config = '',
      }) {
        final options = resolve(
          arguments,
          config: config,
          progressDefault: true,
        );
        return (color: options.color, progress: options.showProgress);
      }

      // Without a color setting, each stream decides for itself.
      check(resolved(const [])).equals((color: null, progress: true));
      check(
        resolved(const [], config: 'color: false\nprogress: false'),
      ).equals((color: false, progress: false));
      check(
        resolved(const [
          '--no-color',
          '--no-progress',
        ], config: 'color: true\nprogress: true'),
      ).equals((color: false, progress: false));
    });

    group('CI', () {
      /// Returns the settings that depend on whether the run is on CI, for a
      /// terminal that shows progress.
      _CiSettings resolved(
        List<String> arguments, {
        String config = '',
        CiRunner? detectedCi,
      }) {
        final options = resolve(
          arguments,
          config: config,
          progressDefault: true,
          detectedCi: detectedCi,
        );
        return (
          ci: options.ci,
          setExitIfChanged: options.setExitIfChanged,
          verbose: options.verbose,
          showProgress: options.showProgress,
          format: options.format,
        );
      }

      const _CiSettings local = (
        ci: null,
        setExitIfChanged: false,
        verbose: false,
        showProgress: true,
        format: 'text',
      );

      _CiSettings onCi(CiRunner ci, {String format = 'text'}) => (
        ci: ci,
        setExitIfChanged: true,
        verbose: true,
        showProgress: false,
        format: format,
      );
      final onGithub = onCi(.githubActions, format: 'github');

      test('a detected service turns on the CI defaults', () {
        check(resolved(const [])).equals(local);
        // GitLab has no annotation format.
        check(resolved(const [], detectedCi: .gitlab)).equals(onCi(.gitlab));
        check(resolved(const [], detectedCi: .githubActions)).equals(onGithub);
      });

      test('an explicit value beats the CI default', () {
        const explicit = (
          ci: CiRunner.githubActions,
          setExitIfChanged: false,
          verbose: false,
          showProgress: true,
          format: 'json',
        );

        check(
          resolved(const [
            '--no-set-exit-if-changed',
            '--no-verbose',
            '--progress',
            '-f',
            'json',
          ], detectedCi: .githubActions),
        ).equals(explicit);
        check(
          resolved(
            const [],
            config: '''
set-exit-if-changed: false
verbose: false
progress: true
format: json
''',
            detectedCi: .githubActions,
          ),
        ).equals(explicit);
      });

      test('`--no-ci` keeps the local defaults on a runner', () {
        check(
          resolved(const ['--no-ci'], detectedCi: .githubActions),
        ).equals(local);
        check(
          resolved(const [], config: 'ci: false', detectedCi: .githubActions),
        ).equals(local);
      });

      test('`--ci` applies the CI defaults anywhere', () {
        check(resolved(const ['--ci'])).equals(onCi(.other));
        // On a known service, `--ci` only confirms it.
        check(
          resolved(const ['--ci'], detectedCi: .githubActions),
        ).equals(onGithub);
        // The command line beats the opt-out of the config file.
        check(
          resolved(
            const ['--ci'],
            config: 'ci: false',
            detectedCi: .githubActions,
          ),
        ).equals(onGithub);
      });
    });

    test('verbose comes from the command line or the config', () {
      check(resolve(const ['--verbose'])).verbose.isTrue;
      check(resolve(const ['-v'])).verbose.isTrue;
      check(resolveFile('verbose: true')).verbose.isTrue;
      check(
        resolve(const ['--no-verbose'], config: 'verbose: true'),
      ).verbose.isFalse;
    });

    test('verbose turns the progress line off, however it was asked for', () {
      // Both write to stderr.
      check(resolve(const ['--verbose', '--progress'])).showProgress.isFalse;
      check(resolveFile('verbose: true\nprogress: true')).showProgress.isFalse;
      check(
        resolve(const ['--progress'], config: 'verbose: true'),
      ).showProgress.isFalse;
      check(
        resolve(const ['--verbose'], progressDefault: true),
      ).showProgress.isFalse;
      check(resolve(const ['--progress'])).showProgress.isTrue;
    });

    test('rejects a `--concurrency` that is not a positive number', () {
      check(() => resolve(const ['--concurrency', '-1']))
          .throws<UsageException>()
          .message
          .contains('-1 is below the minimum (1)');
      check(
        () => resolve(const ['--concurrency', 'lots']),
      ).throws<UsageException>().message.contains('"lots" is not an integer');
    });

    test('reports every problem at once, not just the first', () {
      check(
          () => resolve(const ['-k', 'klass', '-j', '0', '-f', 'nope']),
        ).throws<UsageException>().message
        ..contains("Unknown kind 'klass'")
        ..contains('0 is below the minimum (1)')
        ..contains('`nope` is not an allowed value');
    });
  });

  group('`finderOptions`', () {
    test('hands the finder its share of the settings', () {
      final options = resolve(const [
        '--no-public',
        '--no-project-config',
        '--also',
        'overrides',
        '-e',
        'test/**',
        '-j',
        '4',
      ], config: 'entry-points: [{name: bootstrap}]').finderOptions();

      check(options)
        ..has(
          'rootPath',
          (f) => f.rootPath,
        ).equals(p.normalize(p.absolute('.')))
        ..has('includePublic', (f) => f.includePublic).isFalse
        // Inverted for the finder.
        ..has('skipOverrides', (f) => f.skipOverrides).isFalse
        ..has('excludeGlobs', (f) => f.excludeGlobs).deepEquals(['test/**'])
        ..has(
          'entryPoints',
          (f) => f.entryPoints.map((e) => '$e'),
        ).deepEquals(['bootstrap'])
        ..has('concurrency', (f) => f.concurrency).equals(4);
    });

    test('prefers the Dart executable that its caller passes', () {
      final resolved = resolve(const ['--dart', '/sdk/bin/dart']);

      check(resolved.finderOptions().dartExecutable).equals('/sdk/bin/dart');
      check(
        resolved.finderOptions(dartExecutable: '/other/dart').dartExecutable,
      ).equals('/other/dart');
    });

    group('in a package with a project config', () {
      late Directory package;

      setUp(
        () => package = createTempDir()
          ..write('pubspec.yaml', '''
name: server
dependencies:
  dart_frog: any
  serverpod: any
''')
          ..write('l10n.yaml', ''),
      );

      test('adds the entry points and generated files that it declares', () {
        final options = resolve([
          package.path,
          '--generated-glob',
          'gen/**',
        ], config: 'entry-points: [{name: bootstrap}]').finderOptions();

        check(options)
          ..has(
            'entryPoints.labels',
            (f) => f.entryPoints.map((e) => e.label),
          ).containsEqualInOrder(['bootstrap', 'onRequest'])
          // The template is scanned for unused messages, so it isn't generated.
          ..has(
            'additionalGeneratedGlobs',
            (f) => f.additionalGeneratedGlobs,
          ).deepEquals(['gen/**', 'lib/l10n/app_localizations_*.dart']);
      });

      test('reads none of it with `--no-project-config`', () {
        final options = resolve([
          package.path,
          '--no-project-config',
        ]).finderOptions();

        check(options)
          ..has('entryPoints', (f) => f.entryPoints).isEmpty
          ..has(
            'additionalGeneratedGlobs',
            (f) => f.additionalGeneratedGlobs,
          ).isEmpty;
      });
    });
  });
}

/// The settings that [CiRunner.defaults] sets, and the service itself.
typedef _CiSettings = ({
  CiRunner? ci,
  bool setExitIfChanged,
  bool verbose,
  bool showProgress,
  String format,
});

extension on Subject<ResolvedOptions> {
  Subject<String> get rootPath => has('rootPath', (o) => o.rootPath);
  Subject<String?> get analysisRootPath =>
      has('analysisRootPath', (o) => o.analysisRootPath);
  Subject<List<String>> get includeGlobs =>
      has('includeGlobs', (o) => o.includeGlobs);
  Subject<List<String>> get excludeGlobs =>
      has('excludeGlobs', (o) => o.excludeGlobs);
  Subject<List<String>> get additionalGeneratedGlobs =>
      has('additionalGeneratedGlobs', (o) => o.additionalGeneratedGlobs);
  Subject<Set<SymbolKind>> get kinds => has('kinds', (o) => o.kinds);
  Subject<bool> get includePublic =>
      has('includePublic', (o) => o.includePublic);
  Subject<List<String>> get exportedPackages =>
      has('exportedPackages', (o) => o.exportedPackages);
  Subject<bool> get includeGenerated =>
      has('includeGenerated', (o) => o.includeGenerated);
  Subject<bool> get projectConfig =>
      has('projectConfig', (o) => o.projectConfig);
  Subject<bool> get unusedTranslations =>
      has('unusedTranslations', (o) => o.unusedTranslations);
  Subject<bool> get overrides => has('overrides', (o) => o.overrides);
  Subject<bool> get unusedUnionMembers =>
      has('unusedUnionMembers', (o) => o.unusedUnionMembers);
  Subject<bool> get reportToJson => has('reportToJson', (o) => o.reportToJson);
  Subject<bool> get transitive => has('transitive', (o) => o.transitive);
  Subject<bool> get setExitIfChanged =>
      has('setExitIfChanged', (o) => o.setExitIfChanged);
  Subject<bool> get remove => has('remove', (o) => o.remove);
  Subject<bool> get force => has('force', (o) => o.force);
  Subject<String> get format => has('format', (o) => o.format);
  Subject<bool?> get color => has('color', (o) => o.color);
  Subject<bool> get showProgress => has('showProgress', (o) => o.showProgress);
  Subject<bool> get verbose => has('verbose', (o) => o.verbose);
  Subject<int> get concurrency => has('concurrency', (o) => o.concurrency);
  Subject<String?> get dartExecutable =>
      has('dartExecutable', (o) => o.dartExecutable);
}
