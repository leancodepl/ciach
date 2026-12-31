/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/finder.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/package_config.dart';
import '../support/temp_dir.dart';
import '../support/temp_package.dart';

/// Checks which members of a type that no exported library exports
/// `exported-packages` keeps because another package can still reach the
/// type.
void main() {
  /// Returns the names that a scan of [root] reports with [exportedPackages].
  Future<Set<String>> findUnused(
    Directory root, {
    List<String> exportedPackages = const ['**'],
  }) async {
    final result = await Ciach(
      .new(
        rootPath: root.path,
        exportedPackages: exportedPackages,
        // Lists each dead member. With transitive reporting, a type whose
        // only users are dead would be reported instead of its members.
        transitive: false,
      ),
    ).run();
    return result.unused.map((d) => d.qualifiedName).toSet();
  }

  test(
    'keeps the members of a type from a package that is not exported when an exported package returns it',
    () async {
      final root = createTempDir()
        ..write('pubspec.yaml', 'name: _')
        ..write('a/pubspec.yaml', '''
name: a
environment: {sdk: ^3.10.0}
''')
        ..write('a/.dart_tool/package_config.json', packageConfig({'a': '.'}))
        ..write('a/lib/src/foo.dart', '''
class Foo {
  void bar() {}
}
''')
        ..write('b/pubspec.yaml', '''
name: b
environment: {sdk: ^3.10.0}
dependencies: {a: {path: ../a}}
''')
        ..write(
          'b/.dart_tool/package_config.json',
          packageConfig({'a': '../a', 'b': '.'}),
        )
        ..write('b/lib/b.dart', '''
import 'package:a/src/foo.dart';

Foo get foo => Foo();
''');

      check(
        await findUnused(root, exportedPackages: const ['b']),
      ).doesNotContain('Foo.bar');
    },
  );

  test(
    'reports the members of an internal type when a generated file only names something else like it',
    () async {
      final root = writeTempPackage('ops', {
        'lib/ops.dart': '''
import 'src/config.dart';

void start() => print(Config());
''',
        'lib/src/config.dart': '''
class Config {
  void unused() {}
}
''',
        'lib/api.g.dart': '''
class Config {}

Config config(Config Config) => Config;
''',
      });

      check(await findUnused(root)).contains('Config.unused');
    },
  );

  test(
    'keeps the members of an internal type when a generated file calls its constructor',
    () async {
      final root = writeTempPackage('ops', {
        'lib/src/config.dart': '''
class Config {
  Config();

  void unused() {}
}
''',
        'lib/api.g.dart': '''
import 'src/config.dart' as src;

final config = src.Config();
''',
      });

      check(await findUnused(root)).doesNotContain('Config.unused');
    },
  );

  test(
    'keeps the members of a private type of another library that a public variable gets through its inferred type',
    () async {
      final root = writeTempPackage('ops', {
        'lib/ops.dart': '''
import 'src/made.dart';

final made = makeMade();
''',
        'lib/src/made.dart': '''
class _Made {
  void bar() {}
}

_Made makeMade() => _Made();
''',
      });

      check(await findUnused(root)).doesNotContain('_Made.bar');
    },
  );

  test(
    'keeps the members of a type that a `dynamic` getter returns through a function that no exported library exports',
    () async {
      final root = writeTempPackage('ops', {
        'lib/ops.dart': '''
import 'src/made.dart';

dynamic get made => makeMade();
''',
        'lib/src/made.dart': '''
class Made {
  void bar() {}
}

Made makeMade() => Made();
''',
      });

      check(await findUnused(root)).doesNotContain('Made.bar');
    },
  );

  test(
    'keeps the members of a type that a type reached through a generated part exposes',
    () async {
      final root = writeTempPackage('ops', {
        'lib/ops.dart': '''
import 'src/outer.dart';

part 'ops.g.dart';
''',
        'lib/ops.g.dart': '''
// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'ops.dart';

Outer get outer => Outer();
''',
        'lib/src/outer.dart': '''
import 'inner.dart';

class Outer {
  Inner get inner => Inner();
}
''',
        'lib/src/inner.dart': '''
class Inner {
  void run() {}
}
''',
      });

      check(await findUnused(root)).doesNotContain('Inner.run');
    },
  );
}
