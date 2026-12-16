import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:ciach/src/cli/args.dart';
import 'package:ciach/src/cli/ci.dart';
import 'package:ciach/src/cli/config.dart';
import 'package:ciach/src/cli/options.dart';
import 'package:ciach/src/cli/removed_options.dart';
import 'package:config/config.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/format_exception.dart';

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
kinds: [class, function]
format: github
color: true
progress: true
concurrency: 4
dart: /sdk/bin/dart
''');

      expect(resolved.rootPath, 'packages/app');
      expect(resolved.analysisRootPath, '.');
      expect(resolved.includePublic, isFalse);
      expect(resolved.exportedPackages, ['packages/shared']);
      expect(resolved.includeGenerated, isTrue);
      expect(resolved.projectConfig, isFalse);
      expect(resolved.unusedTranslations, isFalse);
      expect(resolved.overrides, isTrue);
      expect(resolved.unusedUnionMembers, isTrue);
      expect(resolved.reportToJson, isTrue);
      expect(resolved.transitive, isFalse);
      expect(resolved.setExitIfChanged, isTrue);
      expect(resolved.remove, isTrue);
      expect(resolved.force, isTrue);
      expect(resolved.excludeGlobs, ['test/**', 'tool/**']);
      expect(resolved.includeGlobs, ['lib/**']);
      expect(resolved.entryPoints.map((e) => '$e'), [
        'registerWith in lib/**_plugin.dart',
        'bootstrap',
        'Harness.start in test/a.dart or test/b.dart',
        'declarations annotated with `@Story` from `package:stories` or a subtype of it in lib/stories/**',
      ]);
      expect(resolved.additionalGeneratedGlobs, ['lib/l10n/**']);
      expect(resolved.kinds, <SymbolKind>{.class$, .function});
      expect(resolved.format, 'github');
      expect(resolved.color, isTrue);
      expect(resolved.showProgress, isTrue);
      expect(resolved.concurrency, 4);
      expect(resolved.dartExecutable, '/sdk/bin/dart');
      // On its own, since it forces `progress` off.
      expect(resolveFile('verbose: true').verbose, isTrue);
    });

    test('covers every command-line option', () {
      // Anything settable on the command line is settable in the file. The
      // other way round holds too, but for the `entry-points` list, which has
      // no command-line spelling.
      final cliOnly = {'help', 'version', 'config', 'no-config'};
      final optionNames = {
        for (final option in CiachOption.values) ?option.option.argName,
      }.difference(cliOnly);

      expect(configKeys.difference({'path', 'entry-points'}), optionNames);
    });

    test('settings lists what the file sets, and only that', () {
      final config = ConfigFile.parse('''
public: false
exclude: ['test/**']
concurrency: 4
''', origin: 'ciach.yaml');

      expect(config.settings, {
        'public': false,
        'exclude': ['test/**'],
        'concurrency': 4,
      });
      expect(config.path, 'ciach.yaml');
      expect(config.ignored, isFalse);
    });

    test('treats an empty or comment-only file as no settings', () {
      for (final source in ['', '\n', '# nothing here\n']) {
        expect(
          ConfigFile.parse(source, origin: 'ciach.yaml').settings,
          isEmpty,
          reason: 'for ${source.trim()}',
        );
      }
    });

    test('treats a valueless key as unset', () {
      final config = ConfigFile.parse('public:\n', origin: 'ciach.yaml');

      expect(config.settings, isEmpty);
      expect(resolve(const [], config).includePublic, isTrue);
    });

    test('accepts a bare string where a list is expected', () {
      expect(resolveFile("exclude: 'test/**'").excludeGlobs, ['test/**']);
    });

    test('accepts comma-separated kinds in one string', () {
      expect(resolveFile('kinds: class,method').kinds, <SymbolKind>{
        .class$,
        .method,
      });
    });

    test('rejects an unknown option, naming the file and valid keys', () {
      expect(
        () => ConfigFile.parse('publik: false', origin: 'ciach.yaml'),
        throwsA(
          isFormatException('ciach.yaml', contains("unknown option 'publik'")),
        ),
      );
    });

    test('names what replaced a removed option', () {
      Matcher removed(String message) =>
          throwsA(formatExceptionWith(equals(message)));

      expect(
        () => ConfigFile.parse('overrides: true', origin: 'ciach.yaml'),
        removed(
          'ciach.yaml: `overrides` was removed: use `also: [overrides]`.',
        ),
      );
      expect(
        () => ConfigFile.parse('exported: false', origin: 'ciach.yaml'),
        removed(
          "ciach.yaml: `exported` was removed: use `exported-packages: ['**']`.",
        ),
      );
      expect(
        () => ConfigFile.parse(
          'generated-suffix: [.gc.dart]',
          origin: 'ciach.yaml',
        ),
        removed(
          "ciach.yaml: `generated-suffix` was removed: use `generated-glob: ['**/*.gc.dart']`.",
        ),
      );
      expect(
        () => ConfigFile.parse('fail-public: false', origin: 'ciach.yaml'),
        throwsA(
          formatExceptionWith(
            startsWith('ciach.yaml: `fail-public` was removed: '),
          ),
        ),
      );
    });

    test('says to drop a removed option set to what is the default now', () {
      expect(
        () => ConfigFile.parse('overrides: false', origin: 'ciach.yaml'),
        throwsA(
          formatExceptionWith(
            equals(
              'ciach.yaml: `overrides` was removed: that is the default now, so drop it.',
            ),
          ),
        ),
      );
    });

    test('says that operators are reported now for `operators: false`', () {
      expect(
        () => ConfigFile.parse('operators: false', origin: 'ciach.yaml'),
        throwsA(
          formatExceptionWith(
            equals(
              'ciach.yaml: `operators` was removed: operators are reported by default now; to keep one, mark it with `// ciach:ignore`.',
            ),
          ),
        ),
      );
    });

    test('rejects `operators` under also, which is the default now', () {
      expect(
        () => resolve(
          const [],
          .parse('also: [overrides, operators]', origin: 'ciach.yaml'),
        ),
        throwsA(
          isA<UsageException>().having(
            (e) => e.message,
            'message',
            contains(
              '`operators` under `also` was removed: operators are reported by default now, so drop it.',
            ),
          ),
        ),
      );
    });

    test('rejects an unknown value under also', () {
      expect(
        () =>
            resolve(const [], .parse('also: [override]', origin: 'ciach.yaml')),
        throwsA(
          isA<UsageException>().having(
            (e) => e.message,
            'message',
            contains("Unknown value 'override' for `also`."),
          ),
        ),
      );
    });

    test('removedOptionMessage names what replaced a removed flag', () {
      expect(
        removedOptionMessage(['lib', '--no-fail-public']),
        startsWith('`--no-fail-public` was removed: '),
      );
      expect(
        removedOptionMessage(['--report-tojson']),
        '`--report-tojson` was removed: use `--also tojson`.',
      );
      expect(
        removedOptionMessage(['--no-overrides']),
        '`--no-overrides` was removed: that is the default now, so drop it.',
      );
      expect(
        removedOptionMessage(['--operators']),
        '`--operators` was removed: that is the default now, so drop it.',
      );
      expect(
        removedOptionMessage(['--no-operators']),
        '`--no-operators` was removed: operators are reported by default now; to keep one, mark it with `// ciach:ignore`.',
      );
      expect(
        removedOptionMessage(['--also', 'operators']),
        '`--also operators` was removed: operators are reported by default now, so drop it.',
      );
      expect(
        removedOptionMessage(['--also=overrides,operators']),
        '`--also operators` was removed: operators are reported by default now, so drop it.',
      );
      expect(
        removedOptionMessage(['--also', 'overrides, operators']),
        '`--also operators` was removed: operators are reported by default now, so drop it.',
      );
      expect(
        removedOptionMessage(['--exported']),
        '`--exported` was removed: that is the default now, so drop it.',
      );
      expect(
        removedOptionMessage(['--no-exported']),
        "`--no-exported` was removed: use `--exported-packages '**'`.",
      );
      expect(
        removedOptionMessage(['--generated-suffix', '.gc.dart']),
        "`--generated-suffix` was removed: use `--generated-glob '**/*.gc.dart'`.",
      );
      expect(
        removedOptionMessage(['--generated-suffix=.gc.dart']),
        "`--generated-suffix` was removed: use `--generated-glob '**/*.gc.dart'`.",
      );
      expect(
        removedOptionMessage(['--fail-public']),
        '`--fail-public` was removed: that is the default now, so drop it.',
      );
      expect(removedOptionMessage(['--', '--overrides']), isNull);
      expect(removedOptionMessage(['--also', 'overrides']), isNull);
    });

    test('--exported-packages lists the packages whose API is left out', () {
      expect(resolve(['--exported-packages', 'packages/*']).exportedPackages, [
        'packages/*',
      ]);
    });

    test('rejects a top-level document that is not a map', () {
      expect(
        () => ConfigFile.parse('- public', origin: 'ciach.yaml'),
        throwsA(
          isFormatException('ciach.yaml', contains('must be a map of options')),
        ),
      );
    });

    test('rejects malformed YAML', () {
      expect(
        () => ConfigFile.parse('public: [unclosed', origin: 'ciach.yaml'),
        throwsA(isFormatException('ciach.yaml', contains('not valid YAML'))),
      );
    });

    test('rejects a non-boolean flag', () {
      expect(
        () => resolveFile('public: sometimes'),
        throwsA(
          isFormatException(
            'ciach.yaml',
            contains("'public' must be true or false, got a string"),
          ),
        ),
      );
    });

    test('rejects a non-string in a list', () {
      expect(
        () => resolveFile('exclude: [1]'),
        throwsA(isFormatException('ciach.yaml', contains('a list of strings'))),
      );
    });

    test('rejects an unknown format', () {
      expect(
        () => resolveFile('format: xml'),
        throwsA(
          isFormatException(
            'ciach.yaml',
            contains(
              'text, json, github, azure, teamcity, sarif, checkstyle, gitlab',
            ),
          ),
        ),
      );
    });

    test('rejects an unknown kind', () {
      expect(
        () => resolveFile('kinds: [klass]'),
        throwsA(
          isFormatException('ciach.yaml', contains("Unknown kind 'klass'")),
        ),
      );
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
      };
      for (final MapEntry(key: source, value: message) in cases.entries) {
        expect(
          () => resolveFile(source),
          throwsA(isFormatException('ciach.yaml', contains(message))),
          reason: 'for $source',
        );
      }
    });

    test('rejects a non-positive concurrency', () {
      for (final value in ['0', '-2', 'many', '1.5']) {
        expect(
          () => resolveFile('concurrency: $value'),
          throwsA(
            isFormatException('ciach.yaml', contains('positive integer')),
          ),
          reason: 'for concurrency: $value',
        );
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
        expect(
          () => resolve(
            everyOption,
            .parse('$key: {a: b}', origin: 'ciach.yaml'),
          ),
          throwsA(isFormatException('ciach.yaml', contains("'$key'"))),
          reason: 'for a wrong value under $key',
        );
      }
    });
  });

  group('ConfigFile.load', () {
    late Directory tempDir;

    setUp(() {
      tempDir = .systemTemp.createTempSync('ciach_config_test_');
    });

    tearDown(() {
      tempDir.deleteSync(recursive: true);
    });

    void write(String name, String content) =>
        File(p.join(tempDir.path, name)).writeAsStringSync(content);

    test('discovers ciach.yaml in the project directory', () {
      write('ciach.yaml', 'public: false');

      final config = ConfigFile.load(projectDir: tempDir.path);

      expect(config.path, p.join(tempDir.path, 'ciach.yaml'));
      expect(config.settings['public'], isFalse);
    });

    test('discovers ciach.yaml only, not other spellings', () {
      write('ciach.yml', 'format: json');
      write('.ciach.yaml', 'format: json');

      expect(ConfigFile.load(projectDir: tempDir.path).path, isNull);

      write('ciach.yaml', 'format: github');

      expect(
        ConfigFile.load(projectDir: tempDir.path).settings['format'],
        'github',
      );
    });

    test('returns an empty config when the directory has none', () {
      final config = ConfigFile.load(projectDir: tempDir.path);

      expect(config.path, isNull);
      expect(config.settings, isEmpty);
    });

    test('does not look outside the project directory', () {
      write('ciach.yaml', 'public: false');
      final nested = Directory(p.join(tempDir.path, 'nested'))..createSync();

      expect(ConfigFile.load(projectDir: nested.path).path, isNull);
    });

    test('loads an explicit path from outside the project directory', () {
      write('elsewhere.yaml', 'format: json');
      final nested = Directory(p.join(tempDir.path, 'nested'))..createSync();

      final config = ConfigFile.load(
        projectDir: nested.path,
        explicitPath: p.join(tempDir.path, 'elsewhere.yaml'),
      );

      expect(config.settings['format'], 'json');
    });

    test('an explicit path wins over a discoverable file', () {
      write('ciach.yaml', 'format: github');
      write('other.yaml', 'format: json');

      final config = ConfigFile.load(
        projectDir: tempDir.path,
        explicitPath: p.join(tempDir.path, 'other.yaml'),
      );

      expect(config.settings['format'], 'json');
    });

    test('reports a missing explicit path', () {
      expect(
        () => ConfigFile.load(
          projectDir: tempDir.path,
          explicitPath: p.join(tempDir.path, 'nope.yaml'),
        ),
        throwsA(formatExceptionWith(contains('Config file does not exist'))),
      );
    });

    test('ignore reads nothing, but still names the file it skipped', () {
      // Invalid on purpose: --no-config never parses it, so it can't fail.
      write('ciach.yaml', 'publik: [unclosed');

      final config = ConfigFile.load(projectDir: tempDir.path, ignore: true);

      expect(config.ignored, isTrue);
      expect(config.path, p.join(tempDir.path, 'ciach.yaml'));
      expect(config.settings, isEmpty);
    });

    test('ignore reports no path when there was no config anyway', () {
      final config = ConfigFile.load(projectDir: tempDir.path, ignore: true);

      expect(config.ignored, isTrue);
      expect(config.path, isNull);
    });

    test('ignore skips an explicit path, and its would-be errors', () {
      final config = ConfigFile.load(
        projectDir: tempDir.path,
        explicitPath: p.join(tempDir.path, 'nope.yaml'),
        ignore: true,
      );

      expect(config.path, isNull);
    });
  });

  group('resolveOptions', () {
    test('falls back to the built-in defaults with no config and no args', () {
      final resolved = resolve(const []);

      expect(resolved.rootPath, '.');
      expect(resolved.includePublic, isTrue);
      expect(resolved.exportedPackages, isEmpty);
      expect(resolved.includeGenerated, isFalse);
      expect(resolved.projectConfig, isTrue);
      expect(resolved.unusedTranslations, isTrue);
      expect(resolved.overrides, isFalse);
      expect(resolved.unusedUnionMembers, isFalse);
      expect(resolved.reportToJson, isFalse);
      expect(resolved.transitive, isTrue);
      expect(resolved.setExitIfChanged, isFalse);
      expect(resolved.remove, isFalse);
      expect(resolved.force, isFalse);
      expect(resolved.includeGlobs, isEmpty);
      expect(resolved.excludeGlobs, isEmpty);
      expect(resolved.additionalGeneratedGlobs, isEmpty);
      expect(resolved.kinds, FinderOptions.defaultKinds);
      expect(resolved.format, 'text');
      expect(resolved.verbose, isFalse);
      expect(resolved.concurrency, 16);
      expect(resolved.dartExecutable, isNull);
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

      expect(resolved.rootPath, 'packages/other');
      expect(resolved.includePublic, isTrue);
      expect(resolved.includeGenerated, isFalse);
      expect(resolved.format, 'github');
      expect(resolved.color, isTrue);
      expect(resolved.showProgress, isTrue);
      expect(resolved.concurrency, 2);
      expect(resolved.dartExecutable, '/other/dart');
    });

    test('a command-line list replaces the config list, not appends', () {
      final config = ConfigFile.parse(
        "exclude: ['test/**']\nkinds: [class]",
        origin: 'ciach.yaml',
      );

      final resolved = resolve(const ['-e', 'tool/**', '-k', 'method'], config);

      expect(resolved.excludeGlobs, ['tool/**']);
      expect(resolved.kinds, <SymbolKind>{.method});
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

      expect(resolved.excludeGlobs, ['test/**', 'tool/**']);
      expect(resolved.additionalGeneratedGlobs, [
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

      expect(resolved.includePublic, isTrue);
    });

    test('auto-detected color and progress are the last resort', () {
      final auto = resolveWith(const [], const .empty(), progressDefault: true);
      // Each stream decides for itself.
      expect(auto.color, isNull);
      expect(auto.showProgress, isTrue);

      final fromConfig = resolveWith(
        const [],
        .parse('color: false\nprogress: false', origin: 'c.yaml'),
        progressDefault: true,
      );
      expect(fromConfig.color, isFalse);
      expect(fromConfig.showProgress, isFalse);

      final fromArgs = resolveWith(
        const ['--no-color', '--no-progress'],
        .parse('color: true\nprogress: true', origin: 'c.yaml'),
        progressDefault: true,
      );
      expect(fromArgs.color, isFalse);
      expect(fromArgs.showProgress, isFalse);
    });

    group('CI', () {
      test('turns on set-exit-if-changed and off progress', () {
        final local = resolveWith(
          const [],
          const .empty(),
          progressDefault: true,
        );
        expect(local.ci, isNull);
        expect(local.setExitIfChanged, isFalse);
        expect(local.verbose, isFalse);
        expect(local.showProgress, isTrue);
        expect(local.format, 'text');

        final onCi = resolveWith(
          const [],
          const .empty(),
          progressDefault: true,
          detectedCi: .gitlab,
        );
        expect(onCi.ci, CiRunner.gitlab);
        expect(onCi.setExitIfChanged, isTrue);
        expect(onCi.verbose, isTrue);
        expect(onCi.showProgress, isFalse);
        // GitLab has no annotation format.
        expect(onCi.format, 'text');
      });

      test('on GitHub Actions, the format defaults to github', () {
        final resolved = resolveWith(
          const [],
          const .empty(),
          progressDefault: false,
          detectedCi: .githubActions,
        );
        expect(resolved.format, 'github');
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
        expect(fromArgs.ci, CiRunner.githubActions);
        expect(fromArgs.setExitIfChanged, isFalse);
        expect(fromArgs.verbose, isFalse);
        expect(fromArgs.showProgress, isTrue);
        expect(fromArgs.format, 'json');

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
        expect(fromConfig.setExitIfChanged, isFalse);
        expect(fromConfig.verbose, isFalse);
        expect(fromConfig.showProgress, isTrue);
        expect(fromConfig.format, 'text');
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
          expect(resolved.ci, isNull);
          expect(resolved.setExitIfChanged, isFalse);
          expect(resolved.verbose, isFalse);
          expect(resolved.showProgress, isTrue);
          expect(resolved.format, 'text');
        }
      });

      test('--ci applies the CI defaults anywhere', () {
        final forced = resolveWith(
          const ['--ci'],
          const .empty(),
          progressDefault: true,
        );
        expect(forced.ci, CiRunner.other);
        expect(forced.setExitIfChanged, isTrue);
        expect(forced.verbose, isTrue);
        expect(forced.showProgress, isFalse);
        expect(forced.format, 'text');

        // On a known service, --ci only confirms it.
        final confirmed = resolveWith(
          const ['--ci'],
          const .empty(),
          progressDefault: false,
          detectedCi: .githubActions,
        );
        expect(confirmed.ci, CiRunner.githubActions);
        expect(confirmed.format, 'github');

        // The command line beats a config file's opt-out.
        expect(
          resolveWith(
            const ['--ci'],
            .parse('ci: false', origin: 'c.yaml'),
            progressDefault: false,
            detectedCi: .githubActions,
          ).ci,
          CiRunner.githubActions,
        );
      });
    });

    test('verbose comes from the command line or the config', () {
      expect(resolve(const ['--verbose']).verbose, isTrue);
      expect(resolve(const ['-v']).verbose, isTrue);
      expect(resolveFile('verbose: true').verbose, isTrue);
      expect(
        resolve(const [
          '--no-verbose',
        ], .parse('verbose: true', origin: 'c.yaml')).verbose,
        isFalse,
      );
    });

    test('verbose supersedes the progress line', () {
      // Both write to stderr, so verbose wins however progress was asked for.
      expect(
        resolveWith(
          const ['--verbose', '--progress'],
          const .empty(),
          progressDefault: true,
        ).showProgress,
        isFalse,
      );
      expect(
        resolveWith(
          const [],
          .parse('verbose: true\nprogress: true', origin: 'c.yaml'),
          progressDefault: true,
        ).showProgress,
        isFalse,
      );
      expect(
        resolveWith(
          const ['--progress'],
          .parse('verbose: true', origin: 'c.yaml'),
          progressDefault: false,
        ).showProgress,
        isFalse,
      );
      // …but progress still works when verbose is off.
      expect(resolve(const ['--progress']).showProgress, isTrue);
    });

    test('rejects a non-positive --concurrency', () {
      for (final value in ['0', '-1']) {
        expect(
          () => resolve(['--concurrency', value]),
          throwsA(isUsageException(contains('below the minimum (1)'))),
          reason: 'for --concurrency $value',
        );
      }
      expect(
        () => resolve(const ['--concurrency', 'lots']),
        throwsA(isUsageException(contains('lots'))),
      );
    });

    test('rejects an unknown --kinds value', () {
      expect(
        () => resolve(const ['-k', 'klass']),
        throwsA(isUsageException(contains("Unknown kind 'klass'"))),
      );
    });

    test('reports every problem at once, not just the first', () {
      expect(
        () => resolve(const ['-k', 'klass', '-j', '0', '-f', 'nope']),
        throwsA(
          isUsageException(
            allOf(
              contains("Unknown kind 'klass'"),
              contains('below the minimum (1)'),
              contains('`nope` is not an allowed value'),
            ),
          ),
        ),
      );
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

      expect(options.rootPath, p.normalize(p.absolute('.')));
      expect(options.includePublic, isFalse);
      // Inverted for the finder.
      expect(options.skipOverrides, isFalse);
      expect(options.excludeGlobs, ['test/**']);
      expect(options.entryPoints.map((e) => '$e'), ['bootstrap']);
      expect(options.concurrency, 4);
    });
  });

  group('project config', () {
    late Directory package;

    setUp(() {
      package = .systemTemp.createTempSync('ciach_config_project_');
      File(p.join(package.path, 'pubspec.yaml')).writeAsStringSync('''
name: server
dependencies:
  dart_frog: any
  serverpod: any
''');
      File(p.join(package.path, 'l10n.yaml')).writeAsStringSync('');
    });

    tearDown(() => package.deleteSync(recursive: true));

    test('is merged into the finder options', () {
      final options = resolve(
        [package.path, '--generated-glob', 'gen/**'],
        .parse('entry-points: [{name: bootstrap}]', origin: 'ciach.yaml'),
      ).finderOptions();

      expect(
        options.entryPoints.map((e) => e.label),
        containsAllInOrder(['bootstrap', 'onRequest']),
      );
      // The template is scanned for unused messages, so it isn't generated.
      expect(options.additionalGeneratedGlobs, [
        'gen/**',
        'lib/l10n/app_localizations_*.dart',
      ]);
    });

    test('--no-project-config reads none of it', () {
      final options = resolve([
        package.path,
        '--no-project-config',
      ]).finderOptions();

      expect(options.entryPoints, isEmpty);
      expect(options.additionalGeneratedGlobs, isEmpty);
    });
  });
}

/// A [UsageException] whose message matches [message].
Matcher isUsageException(Matcher message) =>
    isA<UsageException>().having((e) => e.message, 'message', message);

/// A [FormatException] whose message names [origin] and matches [message].
Matcher isFormatException(String origin, Matcher message) =>
    formatExceptionWith(allOf(startsWith('$origin:'), message));
