import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/cli/args.dart';
import 'package:ciach/src/cli/config.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/temp_dir.dart';

void main() {
  test('`configKeys` has a key for every command-line option', () {
    // Only `entry-points` and `range-comments` have no command-line spelling,
    // and `path` is the positional argument.
    final cliOnly = {'help', 'version', 'config', 'no-config'};
    final optionNames = {
      for (final option in CiachOption.values) ?option.option.argName,
    }.difference(cliOnly);

    check(
      configKeys.difference({'path', 'entry-points', 'range-comments'}),
    ).deepEquals(optionNames);
  });

  group('ConfigFile.parse', () {
    ConfigFile parse(String source) => .parse(source, origin: 'ciach.yaml');

    /// Returns the message of the exception that parsing [source] throws.
    String? errorIn(String source) {
      try {
        parse(source);
        return null;
      } on FormatException catch (e) {
        return e.message;
      }
    }

    /// Checks that parsing each key of [cases] fails with a message that names
    /// the file and contains the value of the key.
    void checkErrors(Map<String, String> cases) =>
        check({
          for (final source in cases.keys) source: errorIn(source),
        }).deepEquals({
          for (final MapEntry(key: source, value: message) in cases.entries)
            source: Condition.it<Object?>()
              ..isA<String>().which(
                .it()
                  ..startsWith('ciach.yaml:')
                  ..contains(message),
              ),
        });

    test('settings lists what the file sets, and only that', () {
      check(
          parse('''
public: false
exclude: ['test/**']
concurrency: 4
'''),
        )
        ..settings.deepEquals({
          'public': false,
          'exclude': ['test/**'],
          'concurrency': 4,
        })
        ..path.equals('ciach.yaml')
        ..ignored.isFalse;
    });

    test('an empty file, a comment and a key without a value set nothing', () {
      const sources = ['', '\n', '# nothing here\n', 'public:\n'];

      check({
        for (final source in sources) source: parse(source).settings,
      }).deepEquals({for (final source in sources) source: const {}});
    });

    test(
      'rejects an invalid document or setting, naming the file and the problem',
      () {
        checkErrors(const {
          'publik: false': "unknown option 'publik'",
          '- public': 'must be a map of options',
          'public: [unclosed': 'not valid YAML',
          'public: sometimes': "'public' must be true or false, got a string",
          'exclude: [1]': 'a list of strings',
          'format: xml':
              'text, json, github, azure, teamcity, sarif, checkstyle, gitlab',
          'kinds: [klass]': "Unknown kind 'klass'",
          'concurrency: 0': 'positive integer',
          'concurrency: -2': 'positive integer',
          'concurrency: many': 'positive integer',
          'concurrency: 1.5': 'positive integer',
        });
      },
    );

    test('rejects a malformed entry point or range comment, naming the key', () {
      const entryPointShape = "'entry-points[0]' must be `{name:";
      const pairShape = "'range-comments[0]' must be `{start:";

      checkErrors(const {
        'entry-points: {name: a}':
            'a list of `{name, glob}` or `{annotation, glob}` rules',
        'entry-points: [a]': entryPointShape,
        'entry-points: [{glob: lib/**}]': entryPointShape,
        'entry-points: [{name: 1}]': entryPointShape,
        'entry-points: [{name: a-b}]': 'not a declaration name',
        'entry-points: [{name: "Box<T>.convert"}]': 'type parameters are not',
        'entry-points: [{name: a, glob: 1}]': "'entry-points[0].glob' must be",
        'entry-points: [{name: a, glob: [1]}]':
            "'entry-points[0].glob' must be",
        "entry-points: [{name: a, glob: 'lib/['}]": "glob 'lib/[': expected",
        'entry-points: [{annotation: 1}]': entryPointShape,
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
            entryPointShape,
        'entry-points: [{annotation: A, package: a, constants: false}]':
            entryPointShape,
        // A rule has a name or an annotation, not both.
        'entry-points: [{name: a, annotation: A}]': entryPointShape,
        // An unknown field shows the whole rule back.
        'entry-points: [{name: a}, {name: b, file: x}]':
            "'entry-points[1]' must be `{name:",
        'range-comments: {start: a, end: b}': 'a list of `{start, end}` pairs',
        'range-comments: [a]': pairShape,
        'range-comments: [{start: a}]': pairShape,
        'range-comments: [{start: a, end: 1}]': pairShape,
        'range-comments: [{start: a, end: b, tool: c}]': pairShape,
        'range-comments: [{start: // a, end: b}]':
            "'range-comments[0]': '// a' is not the text of a comment",
      });
    });

    test('names the file and the key of a wrong entry point once', () {
      const messages = {
        'entry-points: [{annotation: A}]':
            "ciach.yaml: 'entry-points[0]' needs `package:`, the package that declares `A`, such as `package: stories`.",
        'entry-points: [{annotation: A, package: 1}]':
            "ciach.yaml: 'entry-points[0].package' must be a string, got a number.",
      };

      check({
        for (final source in messages.keys) source: errorIn(source),
      }).deepEquals(messages);
    });

    test('checks the type of every key', () {
      // A map fits no setting.
      checkErrors({for (final key in configKeys) '$key: {a: b}': "'$key'"});
    });

    test('says what replaced a removed option, or why it is not needed', () {
      const messages = {
        'overrides: true':
            'ciach.yaml: `overrides` was removed: use `also: [overrides]`.',
        'overrides: false':
            'ciach.yaml: `overrides` was removed: that is the default now, so drop it.',
        'operators: false':
            'ciach.yaml: `operators` was removed: operators are reported by default now; to keep one, mark it with `// ciach:ignore`.',
        'exported: false':
            "ciach.yaml: `exported` was removed: use `exported-packages: ['**']`.",
        'generated-suffix: [.gc.dart]':
            "ciach.yaml: `generated-suffix` was removed: use `generated-glob: ['**/*.gc.dart']`.",
        'fail-public: false':
            'ciach.yaml: `fail-public` was removed: every finding counts toward the exit code; to leave out what other packages can import, list those packages in `exported-packages`.',
      };

      check({
        for (final source in messages.keys) source: errorIn(source),
      }).deepEquals(messages);
    });
  });

  group('ConfigFile.load', () {
    late Directory tempDir;

    setUp(() => tempDir = createTempDir());

    String pathOf(String name) => p.join(tempDir.path, name);

    test('discovers `ciach.yaml` in the project directory', () {
      tempDir
        ..write('ciach.yaml', 'public: false')
        ..write('ciach.yml', 'format: json');

      check(ConfigFile.load(projectDir: tempDir.path))
        ..path.equals(pathOf('ciach.yaml'))
        ..settings.deepEquals({'public': false})
        ..ignored.isFalse;
    });

    test('finds nothing without a `ciach.yaml`, also not other spellings', () {
      tempDir
        ..write('ciach.yml', 'format: json')
        ..write('.ciach.yaml', 'format: json');

      check(ConfigFile.load(projectDir: tempDir.path))
        ..path.isNull
        ..settings.isEmpty;
    });

    test('does not look above a directory that is in no package', () {
      tempDir
        ..write('ciach.yaml', 'public: false')
        ..write('nested/a.dart', '');

      check(ConfigFile.load(projectDir: pathOf('nested'))).path.isNull;
    });

    test('an explicit path wins over a discoverable file', () {
      tempDir
        ..write('elsewhere.yaml', 'format: json')
        ..write('nested/ciach.yaml', 'format: github');

      check(
        ConfigFile.load(
          projectDir: pathOf('nested'),
          explicitPath: pathOf('elsewhere.yaml'),
        ),
      ).settings.deepEquals({'format': 'json'});
    });

    test('reports a missing explicit path', () {
      check(
        () => ConfigFile.load(
          projectDir: tempDir.path,
          explicitPath: pathOf('nope.yaml'),
        ),
      ).throws<FormatException>().message.contains(
        'Config file does not exist',
      );
    });

    test('`ignore` reads nothing, but still names the file it skipped', () {
      // Invalid, so reading it would fail.
      tempDir.write('ciach.yaml', 'publik: [unclosed');

      check(ConfigFile.load(projectDir: tempDir.path, ignore: true))
        ..ignored.isTrue
        ..path.equals(pathOf('ciach.yaml'))
        ..settings.isEmpty;
    });

    test('`ignore` skips a missing explicit path and names no file', () {
      check(
          ConfigFile.load(
            projectDir: tempDir.path,
            explicitPath: pathOf('nope.yaml'),
            ignore: true,
          ),
        )
        ..ignored.isTrue
        ..path.isNull;
    });
  });
}
