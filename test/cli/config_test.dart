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

      check(resolved.rootPath).equals('packages/app');
      check(resolved.analysisRootPath).equals('.');
      check(resolved.includePublic).isFalse;
      check(resolved.exportedPackages).deepEquals(['packages/shared']);
      check(resolved.includeGenerated).isTrue;
      check(resolved.projectConfig).isFalse;
      check(resolved.unusedTranslations).isFalse;
      check(resolved.overrides).isTrue;
      check(resolved.unusedUnionMembers).isTrue;
      check(resolved.reportToJson).isTrue;
      check(resolved.transitive).isFalse;
      check(resolved.setExitIfChanged).isTrue;
      check(resolved.remove).isTrue;
      check(resolved.force).isTrue;
      check(resolved.excludeGlobs).deepEquals(['test/**', 'tool/**']);
      check(resolved.includeGlobs).deepEquals(['lib/**']);
      check(resolved.entryPoints.map((e) => '$e')).deepEquals([
        'registerWith in lib/**_plugin.dart',
        'bootstrap',
        'Harness.start in test/a.dart or test/b.dart',
        'declarations annotated with `@Story` from `package:stories` or a subtype of it in lib/stories/**',
      ]);
      check(
        resolved.rangeComments.map((pair) => (pair.start, pair.end)),
      ).deepEquals([('my-tool:off', 'my-tool:on')]);
      check(resolved.additionalGeneratedGlobs).deepEquals(['lib/l10n/**']);
      check(resolved.kinds).deepEquals(<SymbolKind>{.class$, .function});
      check(resolved.format).equals('github');
      check(resolved.color).equals(true);
      check(resolved.showProgress).isTrue;
      check(resolved.concurrency).equals(4);
      check(resolved.dartExecutable).equals('/sdk/bin/dart');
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

      check(config.settings).deepEquals({
        'public': false,
        'exclude': ['test/**'],
        'concurrency': 4,
      });
      check(config.path).equals('ciach.yaml');
      check(config.ignored).isFalse;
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

      check(config.path).equals(p.join(tempDir.path, 'ciach.yaml'));
      check(config.settings['public']).equals(false);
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

      check(config.path).isNull;
      check(config.settings).isEmpty;
    });

    test('does not look outside the project directory', () {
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

      check(config.ignored).isTrue;
      check(config.path).equals(p.join(tempDir.path, 'ciach.yaml'));
      check(config.settings).isEmpty;
    });

    test('ignore reports no path when there was no config anyway', () {
      final config = ConfigFile.load(projectDir: tempDir.path, ignore: true);

      check(config.ignored).isTrue;
      check(config.path).isNull;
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

      check(resolved.rootPath).equals('.');
      check(resolved.includePublic).isTrue;
      check(resolved.exportedPackages).isEmpty;
      check(resolved.includeGenerated).isFalse;
      check(resolved.projectConfig).isTrue;
      check(resolved.unusedTranslations).isTrue;
      check(resolved.overrides).isFalse;
      check(resolved.unusedUnionMembers).isFalse;
      check(resolved.reportToJson).isFalse;
      check(resolved.transitive).isTrue;
      check(resolved.setExitIfChanged).isFalse;
      check(resolved.remove).isFalse;
      check(resolved.force).isFalse;
      check(resolved.includeGlobs).isEmpty;
      check(resolved.excludeGlobs).isEmpty;
      check(resolved.additionalGeneratedGlobs).isEmpty;
      check(resolved.kinds).deepEquals(FinderOptions.defaultKinds);
      check(resolved.format).equals('text');
      check(resolved.verbose).isFalse;
      check(resolved.concurrency).equals(16);
      check(resolved.dartExecutable).isNull;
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

      check(resolved.rootPath).equals('packages/other');
      check(resolved.includePublic).isTrue;
      check(resolved.includeGenerated).isFalse;
      check(resolved.format).equals('github');
      check(resolved.color).equals(true);
      check(resolved.showProgress).isTrue;
      check(resolved.concurrency).equals(2);
      check(resolved.dartExecutable).equals('/other/dart');
    });

    test('a command-line list replaces the config list, not appends', () {
      final config = ConfigFile.parse(
        "exclude: ['test/**']\nkinds: [class]",
        origin: 'ciach.yaml',
      );

      final resolved = resolve(const ['-e', 'tool/**', '-k', 'method'], config);

      check(resolved.excludeGlobs).deepEquals(['tool/**']);
      check(resolved.kinds).deepEquals(<SymbolKind>{.method});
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

      check(resolved.excludeGlobs).deepEquals(['test/**', 'tool/**']);
      check(
        resolved.additionalGeneratedGlobs,
      ).deepEquals(['lib/l10n/**', 'third_party/**']);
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
      check(auto.color).isNull;
      check(auto.showProgress).isTrue;

      final fromConfig = resolveWith(
        const [],
        .parse('color: false\nprogress: false', origin: 'c.yaml'),
        progressDefault: true,
      );
      check(fromConfig.color).equals(false);
      check(fromConfig.showProgress).isFalse;

      final fromArgs = resolveWith(
        const ['--no-color', '--no-progress'],
        .parse('color: true\nprogress: true', origin: 'c.yaml'),
        progressDefault: true,
      );
      check(fromArgs.color).equals(false);
      check(fromArgs.showProgress).isFalse;
    });

    group('CI', () {
      test('turns on set-exit-if-changed and off progress', () {
        final local = resolveWith(
          const [],
          const .empty(),
          progressDefault: true,
        );
        check(local.ci).isNull;
        check(local.setExitIfChanged).isFalse;
        check(local.verbose).isFalse;
        check(local.showProgress).isTrue;
        check(local.format).equals('text');

        final onCi = resolveWith(
          const [],
          const .empty(),
          progressDefault: true,
          detectedCi: .gitlab,
        );
        check(onCi.ci).equals(.gitlab);
        check(onCi.setExitIfChanged).isTrue;
        check(onCi.verbose).isTrue;
        check(onCi.showProgress).isFalse;
        // GitLab has no annotation format.
        check(onCi.format).equals('text');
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
        check(fromArgs.ci).equals(.githubActions);
        check(fromArgs.setExitIfChanged).isFalse;
        check(fromArgs.verbose).isFalse;
        check(fromArgs.showProgress).isTrue;
        check(fromArgs.format).equals('json');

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
        check(fromConfig.setExitIfChanged).isFalse;
        check(fromConfig.verbose).isFalse;
        check(fromConfig.showProgress).isTrue;
        check(fromConfig.format).equals('text');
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
          check(resolved.ci).isNull;
          check(resolved.setExitIfChanged).isFalse;
          check(resolved.verbose).isFalse;
          check(resolved.showProgress).isTrue;
          check(resolved.format).equals('text');
        }
      });

      test('--ci applies the CI defaults anywhere', () {
        final forced = resolveWith(
          const ['--ci'],
          const .empty(),
          progressDefault: true,
        );
        check(forced.ci).equals(.other);
        check(forced.setExitIfChanged).isTrue;
        check(forced.verbose).isTrue;
        check(forced.showProgress).isFalse;
        check(forced.format).equals('text');

        // On a known service, --ci only confirms it.
        final confirmed = resolveWith(
          const ['--ci'],
          const .empty(),
          progressDefault: false,
          detectedCi: .githubActions,
        );
        check(confirmed.ci).equals(.githubActions);
        check(confirmed.format).equals('github');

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

      check(options.rootPath).equals(p.normalize(p.absolute('.')));
      check(options.includePublic).isFalse;
      // Inverted for the finder.
      check(options.skipOverrides).isFalse;
      check(options.excludeGlobs).deepEquals(['test/**']);
      check(options.entryPoints.map((e) => '$e')).deepEquals(['bootstrap']);
      check(options.concurrency).equals(4);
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

      check(
        options.entryPoints.map((e) => e.label),
      ).containsEqualInOrder(['bootstrap', 'onRequest']);
      // The template is scanned for unused messages, so it isn't generated.
      check(
        options.additionalGeneratedGlobs,
      ).deepEquals(['gen/**', 'lib/l10n/app_localizations_*.dart']);
    });

    test('--no-project-config reads none of it', () {
      final options = resolve([
        package.path,
        '--no-project-config',
      ]).finderOptions();

      check(options.entryPoints).isEmpty;
      check(options.additionalGeneratedGlobs).isEmpty;
    });
  });
}
