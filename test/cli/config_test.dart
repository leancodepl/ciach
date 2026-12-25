import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/cli/args.dart';
import 'package:ciach/src/cli/ci.dart';
import 'package:ciach/src/cli/config.dart';
import 'package:ciach/src/cli/options.dart';
import 'package:config/config.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/temp_dir.dart';

void main() {
  /// Resolves [arguments] against [config], the environment-probed defaults
  /// given explicitly so no test depends on the terminal or CI it runs in.
  ResolvedOptions resolveWith(
    List<String> arguments,
    ConfigFile config, {
    required bool progressDefault,
    CiRunner? detectedCi,
  }) => resolveOptions(
    resolveConfiguration(arguments, config),
    progressDefault: progressDefault,
    detectedCi: detectedCi,
  );

  /// As above, with progress off unless asked for.
  ResolvedOptions resolve(List<String> arguments, [ConfigFile? config]) =>
      resolveWith(arguments, config ?? const .empty(), progressDefault: false);

  /// What a config [source] alone resolves to.
  ResolvedOptions resolveFile(String source) =>
      resolve(const [], .parse(source, origin: 'ciach.yaml'));

  group('ConfigFile.parse', () {
    test('reads every option', () {
      // Checked through the merge, which is what the CLI does with them.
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
        // The globs are held relative to the package root, which is ciach's
        // here.
        ..includePublic.isFalse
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
      // On its own, since it forces `progress` off.
      check(resolveFile('verbose: true').verbose).isTrue;
    });

    test('covers every command-line option', () {
      // Anything settable on the command line is settable in the file. The
      // other way round holds too, but for `entry-points` and
      // `range-comments`, which have no command-line spelling.
      final cliOnly = {'help', 'version', 'config', 'no-config'};
      final optionNames = {
        for (final option in CiachOption.values) ?option.option.argName,
      }.difference(cliOnly);

      check(
        configKeys.difference({'path', 'entry-points', 'range-comments'}),
      ).deepEquals(optionNames);
    });

    test('settings lists what the file sets, and only that', () {
      final config = ConfigFile.parse('''
public: false
exclude: ['test/**']
concurrency: 4
''', origin: 'ciach.yaml');

      check(config)
        ..settings.deepEquals({
          'public': false,
          'exclude': ['test/**'],
          'concurrency': 4,
        })
        ..path.equals('ciach.yaml')
        ..ignored.isFalse;
    });

    test('treats an empty or comment-only file as no settings', () {
      for (final source in ['', '\n', '# nothing here\n']) {
        check(
          ConfigFile.parse(source, origin: 'ciach.yaml').settings,
          because: 'for ${source.trim()}',
        ).isEmpty;
      }
    });

    test('treats a valueless key as unset', () {
      final config = ConfigFile.parse('public:\n', origin: 'ciach.yaml');

      check(config.settings).isEmpty;
      check(resolve(const [], config).includePublic).isTrue;
    });

    test('accepts a bare string where a list is expected', () {
      check(
        resolveFile("exclude: 'test/**'").excludeGlobs,
      ).deepEquals(['test/**']);
    });

    test('accepts comma-separated kinds in one string', () {
      check(
        resolveFile('kinds: class,method').kinds,
      ).deepEquals(<SymbolKind>{.class$, .method});
    });

    test('rejects an unknown option, naming the file and valid keys', () {
      check(
          () => ConfigFile.parse('publik: false', origin: 'ciach.yaml'),
        ).throws<FormatException>().message
        ..startsWith('ciach.yaml:')
        ..contains("unknown option 'publik'");
    });

    test('names what replaced a removed option', () {
      void checkRemoved(String config, String message) => check(
        () => ConfigFile.parse(config, origin: 'ciach.yaml'),
      ).throws<FormatException>().message.equals(message);

      checkRemoved(
        'overrides: true',
        'ciach.yaml: `overrides` was removed: use `also: [overrides]`.',
      );
      checkRemoved(
        'exported: false',
        "ciach.yaml: `exported` was removed: use `exported-packages: ['**']`.",
      );
      checkRemoved(
        'generated-suffix: [.gc.dart]',
        "ciach.yaml: `generated-suffix` was removed: use `generated-glob: ['**/*.gc.dart']`.",
      );
      check(() => ConfigFile.parse('fail-public: false', origin: 'ciach.yaml'))
          .throws<FormatException>()
          .message
          .startsWith('ciach.yaml: `fail-public` was removed: ');
    });

    test('says to drop a removed option set to what is the default now', () {
      check(
        () => ConfigFile.parse('overrides: false', origin: 'ciach.yaml'),
      ).throws<FormatException>().message.equals(
        'ciach.yaml: `overrides` was removed: that is the default now, so drop it.',
      );
    });

    test('says that operators are reported now for `operators: false`', () {
      check(
        () => ConfigFile.parse('operators: false', origin: 'ciach.yaml'),
      ).throws<FormatException>().message.equals(
        'ciach.yaml: `operators` was removed: operators are reported by default now; to keep one, mark it with `// ciach:ignore`.',
      );
    });

    test('rejects `operators` under also, which is the default now', () {
      check(
        () => resolve(
          const [],
          .parse('also: [overrides, operators]', origin: 'ciach.yaml'),
        ),
      ).throws<UsageException>().message.contains(
        '`operators` under `also` was removed: operators are reported by default now, so drop it.',
      );
    });

    test('rejects an unknown value under also', () {
      check(
        () =>
            resolve(const [], .parse('also: [override]', origin: 'ciach.yaml')),
      ).throws<UsageException>().message.contains(
        "Unknown value 'override' for `also`.",
      );
    });

    test('--exported-packages lists the packages whose API is left out', () {
      check(
        resolve(['--exported-packages', 'packages/*']).exportedPackages,
      ).deepEquals(['packages/*']);
    });

    test('rejects a top-level document that is not a map', () {
      check(
          () => ConfigFile.parse('- public', origin: 'ciach.yaml'),
        ).throws<FormatException>().message
        ..startsWith('ciach.yaml:')
        ..contains('must be a map of options');
    });

    test('rejects malformed YAML', () {
      check(
          () => ConfigFile.parse('public: [unclosed', origin: 'ciach.yaml'),
        ).throws<FormatException>().message
        ..startsWith('ciach.yaml:')
        ..contains('not valid YAML');
    });

    test('rejects a non-boolean flag', () {
      check(
          () => resolveFile('public: sometimes'),
        ).throws<FormatException>().message
        ..startsWith('ciach.yaml:')
        ..contains("'public' must be true or false, got a string");
    });

    test('rejects a non-string in a list', () {
      check(() => resolveFile('exclude: [1]')).throws<FormatException>().message
        ..startsWith('ciach.yaml:')
        ..contains('a list of strings');
    });

    test('rejects an unknown format', () {
      check(() => resolveFile('format: xml')).throws<FormatException>().message
        ..startsWith('ciach.yaml:')
        ..contains(
          'text, json, github, azure, teamcity, sarif, checkstyle, gitlab',
        );
    });

    test('rejects an unknown kind', () {
      check(
          () => resolveFile('kinds: [klass]'),
        ).throws<FormatException>().message
        ..startsWith('ciach.yaml:')
        ..contains("Unknown kind 'klass'");
    });

    test('rejects a malformed entry point, naming the key', () {
      final cases = {
        'entry-points: {name: a}':
            'a list of `{name, glob}` or `{annotation, glob}` rules',
        'entry-points: [a]': "'entry-points[0]' must be `{name:",
        'entry-points: [{glob: lib/**}]': "'entry-points[0]' must be `{name:",
        'entry-points: [{name: 1}]': "'entry-points[0]' must be `{name:",
        'entry-points: [{name: a-b}]': 'not a declaration name',
        'entry-points: [{name: "Box<T>.convert"}]': 'type parameters are not',
        'entry-points: [{name: a, glob: 1}]': "'entry-points[0].glob' must be",
        'entry-points: [{name: a, glob: [1]}]':
            "'entry-points[0].glob' must be",
        "entry-points: [{name: a, glob: 'lib/['}]": "glob 'lib/[': expected",
        'entry-points: [{annotation: 1}]': "'entry-points[0]' must be `{name:",
        'entry-points: [{annotation: A}]':
            "'entry-points[0]' needs `package:`, the package that declares `A`",
        'entry-points: [{annotation: A.b, package: a}]': 'not a class name',
        "entry-points: [{annotation: '@Story', package: a}]":
            'without `@`, such as `Story`',
        'entry-points: [{annotation: A, package: a, glob: 1}]':
            "'entry-points[0].glob' must be",
        'entry-points: [{annotation: A, package: 1}]':
            "'entry-points[0].package' must be a string",
        'entry-points: [{annotation: A, package: "package:a"}]':
            'not a package name',
        // A config rule always counts subtypes and constants.
        'entry-points: [{annotation: A, package: a, subtypes: false}]':
            "'entry-points[0]' must be `{name:",
        'entry-points: [{annotation: A, package: a, constants: false}]':
            "'entry-points[0]' must be `{name:",
        // A rule has a name or an annotation, not both.
        'entry-points: [{name: a, annotation: A}]':
            "'entry-points[0]' must be `{name:",
        // An unknown field shows the whole rule back.
        'entry-points: [{name: a}, {name: b, file: x}]':
            "'entry-points[1]' must be `{name:",
        'range-comments: {start: a, end: b}': 'a list of `{start, end}` pairs',
        'range-comments: [a]': "'range-comments[0]' must be `{start:",
        'range-comments: [{start: a}]': "'range-comments[0]' must be `{start:",
        'range-comments: [{start: a, end: 1}]':
            "'range-comments[0]' must be `{start:",
        'range-comments: [{start: a, end: b, tool: c}]':
            "'range-comments[0]' must be `{start:",
        'range-comments: [{start: // a, end: b}]':
            "'range-comments[0]': '// a' is not the text of a comment",
      };
      for (final MapEntry(key: source, value: message) in cases.entries) {
        check(
            () => resolveFile(source),
            because: 'for $source',
          ).throws<FormatException>().message
          ..startsWith('ciach.yaml:')
          ..contains(message);
      }
    });

    test('rejects a non-positive concurrency', () {
      for (final value in ['0', '-2', 'many', '1.5']) {
        check(
            () => resolveFile('concurrency: $value'),
            because: 'for concurrency: $value',
          ).throws<FormatException>().message
          ..startsWith('ciach.yaml:')
          ..contains('positive integer');
      }
    });

    test('checks the type of every key, even one the argv overrides', () {
      // Every option is given on the command line below, so only the eager
      // check when the file is parsed can still catch the bad value. A map fits
      // no setting, so it is the one wrong value that works for every key.
      const everyOption = [
        '--public',
        '--generated',
        '--project-config',
        '--unused-translations',
        '--also',
        'overrides',
        '--set-exit-if-changed',
        '--remove',
        '--force',
        '-e',
        'test/**',
        '-i',
        'lib/**',
        '--generated-glob',
        'lib/l10n/**',
        '-k',
        'class',
        '-f',
        'json',
        '--color',
        '--progress',
        '--verbose',
        '-j',
        '2',
        '--dart',
        '/sdk/bin/dart',
        'lib',
      ];

      for (final key in configKeys) {
        check(
            () => resolve(
              everyOption,
              .parse('$key: {a: b}', origin: 'ciach.yaml'),
            ),
            because: 'for a wrong value under $key',
          ).throws<FormatException>().message
          ..startsWith('ciach.yaml:')
          ..contains("'$key'");
      }
    });
  });

  group('ConfigFile.load', () {
    late Directory tempDir;

    setUp(() => tempDir = createTempDir());

    void write(String name, String content) =>
        File(p.join(tempDir.path, name)).writeAsStringSync(content);

    test('discovers ciach.yaml in the project directory', () {
      write('ciach.yaml', 'public: false');

      final config = ConfigFile.load(projectDir: tempDir.path);

      check(config)
        ..path.equals(p.join(tempDir.path, 'ciach.yaml'))
        ..settings['public'].equals(false);
    });

    test('discovers ciach.yaml only, not other spellings', () {
      write('ciach.yml', 'format: json');
      write('.ciach.yaml', 'format: json');

      check(ConfigFile.load(projectDir: tempDir.path).path).isNull;

      write('ciach.yaml', 'format: github');

      check(
        ConfigFile.load(projectDir: tempDir.path).settings['format'],
      ).equals('github');
    });

    test('returns an empty config when the directory has none', () {
      final config = ConfigFile.load(projectDir: tempDir.path);

      check(config)
        ..path.isNull
        ..settings.isEmpty;
    });

    test('does not look above a directory that is in no package', () {
      write('ciach.yaml', 'public: false');
      final nested = Directory(p.join(tempDir.path, 'nested'))..createSync();

      check(ConfigFile.load(projectDir: nested.path).path).isNull;
    });

    test('loads an explicit path from outside the project directory', () {
      write('elsewhere.yaml', 'format: json');
      final nested = Directory(p.join(tempDir.path, 'nested'))..createSync();

      final config = ConfigFile.load(
        projectDir: nested.path,
        explicitPath: p.join(tempDir.path, 'elsewhere.yaml'),
      );

      check(config.settings['format']).equals('json');
    });

    test('an explicit path wins over a discoverable file', () {
      write('ciach.yaml', 'format: github');
      write('other.yaml', 'format: json');

      final config = ConfigFile.load(
        projectDir: tempDir.path,
        explicitPath: p.join(tempDir.path, 'other.yaml'),
      );

      check(config.settings['format']).equals('json');
    });

    test('reports a missing explicit path', () {
      check(
        () => ConfigFile.load(
          projectDir: tempDir.path,
          explicitPath: p.join(tempDir.path, 'nope.yaml'),
        ),
      ).throws<FormatException>().message.contains(
        'Config file does not exist',
      );
    });

    test('ignore reads nothing, but still names the file it skipped', () {
      // Invalid on purpose: --no-config never parses it, so it can't fail.
      write('ciach.yaml', 'publik: [unclosed');

      final config = ConfigFile.load(projectDir: tempDir.path, ignore: true);

      check(config)
        ..ignored.isTrue
        ..path.equals(p.join(tempDir.path, 'ciach.yaml'))
        ..settings.isEmpty;
    });

    test('ignore reports no path when there was no config anyway', () {
      final config = ConfigFile.load(projectDir: tempDir.path, ignore: true);

      check(config)
        ..ignored.isTrue
        ..path.isNull;
    });

    test('ignore skips an explicit path, and its would-be errors', () {
      final config = ConfigFile.load(
        projectDir: tempDir.path,
        explicitPath: p.join(tempDir.path, 'nope.yaml'),
        ignore: true,
      );

      check(config.path).isNull;
    });
  });

  group('resolveOptions', () {
    test('falls back to the built-in defaults with no config and no args', () {
      final resolved = resolve(const []);

      check(resolved)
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
      final config = ConfigFile.parse('''
path: packages/app
public: false
generated: true
format: json
color: false
progress: false
concurrency: 4
dart: /sdk/bin/dart
''', origin: 'ciach.yaml');

      final resolved = resolve(const [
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
      ], config);

      check(resolved)
        ..rootPath.equals('packages/other')
        ..includePublic.isTrue
        ..includeGenerated.isFalse
        ..format.equals('github')
        ..color.equals(true)
        ..showProgress.isTrue
        ..concurrency.equals(2)
        ..dartExecutable.equals('/other/dart');
    });

    test('a command-line list replaces the config list, not appends', () {
      final config = ConfigFile.parse(
        "exclude: ['test/**']\nkinds: [class]",
        origin: 'ciach.yaml',
      );

      final resolved = resolve(const ['-e', 'tool/**', '-k', 'method'], config);

      check(resolved)
        ..excludeGlobs.deepEquals(['tool/**'])
        ..kinds.deepEquals(<SymbolKind>{.method});
    });

    test('repeated command-line values all survive', () {
      final resolved = resolve(const [
        '-e',
        'test/**',
        '-e',
        'tool/**',
        '--generated-glob',
        'lib/l10n/**',
        '--generated-glob',
        'third_party/**',
      ]);

      check(resolved)
        ..excludeGlobs.deepEquals(['test/**', 'tool/**'])
        ..additionalGeneratedGlobs.deepEquals([
          'lib/l10n/**',
          'third_party/**',
        ]);
    });

    test('explicitly passing a flag at its default value still wins', () {
      // --public matches the default, so only the layer it came from tells it
      // apart from an absent flag — and it has to, to beat `public: false`.
      final resolved = resolve(const [
        '--public',
      ], .parse('public: false', origin: 'ciach.yaml'));

      check(resolved.includePublic).isTrue;
    });

    test('auto-detected color and progress are the last resort', () {
      final auto = resolveWith(const [], const .empty(), progressDefault: true);
      // Each stream decides for itself.
      check(auto)
        ..color.isNull
        ..showProgress.isTrue;

      final fromConfig = resolveWith(
        const [],
        .parse('color: false\nprogress: false', origin: 'c.yaml'),
        progressDefault: true,
      );
      check(fromConfig)
        ..color.equals(false)
        ..showProgress.isFalse;

      final fromArgs = resolveWith(
        const ['--no-color', '--no-progress'],
        .parse('color: true\nprogress: true', origin: 'c.yaml'),
        progressDefault: true,
      );
      check(fromArgs)
        ..color.equals(false)
        ..showProgress.isFalse;
    });

    group('CI', () {
      test('turns on set-exit-if-changed and off progress', () {
        final local = resolveWith(
          const [],
          const .empty(),
          progressDefault: true,
        );
        check(local)
          ..ci.isNull
          ..setExitIfChanged.isFalse
          ..verbose.isFalse
          ..showProgress.isTrue
          ..format.equals('text');

        final onCi = resolveWith(
          const [],
          const .empty(),
          progressDefault: true,
          detectedCi: .gitlab,
        );
        check(onCi)
          ..ci.equals(.gitlab)
          ..setExitIfChanged.isTrue
          ..verbose.isTrue
          ..showProgress.isFalse
          // GitLab has no annotation format.
          ..format.equals('text');
      });

      test('on GitHub Actions, the format defaults to github', () {
        final resolved = resolveWith(
          const [],
          const .empty(),
          progressDefault: false,
          detectedCi: .githubActions,
        );
        check(resolved.format).equals('github');
      });

      test('an explicit value beats the CI default', () {
        final fromArgs = resolveWith(
          const [
            '--no-set-exit-if-changed',
            '--no-verbose',
            '--progress',
            '-f',
            'json',
          ],
          const .empty(),
          progressDefault: false,
          detectedCi: .githubActions,
        );
        check(fromArgs)
          ..ci.equals(.githubActions)
          ..setExitIfChanged.isFalse
          ..verbose.isFalse
          ..showProgress.isTrue
          ..format.equals('json');

        final fromConfig = resolveWith(
          const [],
          .parse('''
set-exit-if-changed: false
verbose: false
progress: true
format: text''', origin: 'c.yaml'),
          progressDefault: false,
          detectedCi: .githubActions,
        );
        check(fromConfig)
          ..setExitIfChanged.isFalse
          ..verbose.isFalse
          ..showProgress.isTrue
          ..format.equals('text');
      });

      test('--no-ci keeps the local defaults on a runner', () {
        for (final resolved in [
          resolveWith(
            const ['--no-ci'],
            const .empty(),
            progressDefault: true,
            detectedCi: .githubActions,
          ),
          resolveWith(
            const [],
            .parse('ci: false', origin: 'c.yaml'),
            progressDefault: true,
            detectedCi: .githubActions,
          ),
        ]) {
          check(resolved)
            ..ci.isNull
            ..setExitIfChanged.isFalse
            ..verbose.isFalse
            ..showProgress.isTrue
            ..format.equals('text');
        }
      });

      test('--ci applies the CI defaults anywhere', () {
        final forced = resolveWith(
          const ['--ci'],
          const .empty(),
          progressDefault: true,
        );
        check(forced)
          ..ci.equals(.other)
          ..setExitIfChanged.isTrue
          ..verbose.isTrue
          ..showProgress.isFalse
          ..format.equals('text');

        // On a known service, --ci only confirms it.
        final confirmed = resolveWith(
          const ['--ci'],
          const .empty(),
          progressDefault: false,
          detectedCi: .githubActions,
        );
        check(confirmed)
          ..ci.equals(.githubActions)
          ..format.equals('github');

        // The command line beats a config file's opt-out.
        check(
          resolveWith(
            const ['--ci'],
            .parse('ci: false', origin: 'c.yaml'),
            progressDefault: false,
            detectedCi: .githubActions,
          ).ci,
        ).equals(.githubActions);
      });
    });

    test('verbose comes from the command line or the config', () {
      check(resolve(const ['--verbose']).verbose).isTrue;
      check(resolve(const ['-v']).verbose).isTrue;
      check(resolveFile('verbose: true').verbose).isTrue;
      check(
        resolve(const [
          '--no-verbose',
        ], .parse('verbose: true', origin: 'c.yaml')).verbose,
      ).isFalse;
    });

    test('verbose supersedes the progress line', () {
      // Both write to stderr, so verbose wins however progress was asked for.
      check(
        resolveWith(
          const ['--verbose', '--progress'],
          const .empty(),
          progressDefault: true,
        ).showProgress,
      ).isFalse;
      check(
        resolveWith(
          const [],
          .parse('verbose: true\nprogress: true', origin: 'c.yaml'),
          progressDefault: true,
        ).showProgress,
      ).isFalse;
      check(
        resolveWith(
          const ['--progress'],
          .parse('verbose: true', origin: 'c.yaml'),
          progressDefault: false,
        ).showProgress,
      ).isFalse;
      // …but progress still works when verbose is off.
      check(resolve(const ['--progress']).showProgress).isTrue;
    });

    test('rejects a non-positive --concurrency', () {
      for (final value in ['0', '-1']) {
        check(
          () => resolve(['--concurrency', value]),
          because: 'for --concurrency $value',
        ).throws<UsageException>().message.contains('below the minimum (1)');
      }
      check(
        () => resolve(const ['--concurrency', 'lots']),
      ).throws<UsageException>().message.contains('lots');
    });

    test('rejects an unknown --kinds value', () {
      check(
        () => resolve(const ['-k', 'klass']),
      ).throws<UsageException>().message.contains("Unknown kind 'klass'");
    });

    test('reports every problem at once, not just the first', () {
      check(
          () => resolve(const ['-k', 'klass', '-j', '0', '-f', 'nope']),
        ).throws<UsageException>().message
        ..contains("Unknown kind 'klass'")
        ..contains('below the minimum (1)')
        ..contains('`nope` is not an allowed value');
    });

    test('hands the finder its share of the settings', () {
      final resolved = resolve(const [
        '--no-public',
        '--no-project-config',
        '--also',
        'overrides',
        '-e',
        'test/**',
        '-j',
        '4',
      ], .parse('entry-points: [{name: bootstrap}]', origin: 'ciach.yaml'));
      final options = resolved.finderOptions();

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
  });

  group('project config', () {
    late Directory package;

    setUp(() {
      package = createTempDir();
      File(p.join(package.path, 'pubspec.yaml')).writeAsStringSync('''
name: server
dependencies:
  dart_frog: any
  serverpod: any
''');
      File(p.join(package.path, 'l10n.yaml')).writeAsStringSync('');
    });

    test('is merged into the finder options', () {
      final options = resolve(
        [package.path, '--generated-glob', 'gen/**'],
        .parse('entry-points: [{name: bootstrap}]', origin: 'ciach.yaml'),
      ).finderOptions();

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

    test('--no-project-config reads none of it', () {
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
}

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
  Subject<CiRunner?> get ci => has('ci', (o) => o.ci);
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
