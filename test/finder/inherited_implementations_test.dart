/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/settle/never_read_fields.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/copy_tree.dart';
import '../support/dart_analyze.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/find_unused.dart';
import '../support/package_config.dart';
import '../support/temp_dir.dart';
import '../support/temp_package.dart';

void main() {
  setUpAll(resolveExample);

  const fixture = [
    'lib/scenarios/inherited_implementations.dart',
    'lib/scenarios/inherited_implementations_uses.dart',
  ];

  for (final transitive in const [true, false]) {
    test(
      'keeps a member that a class inherits as the implementation of an interface member, and reports the members of the same names in unrelated classes, with `transitive: $transitive`',
      () async {
        final result = await runFinder(
          include: fixture,
          exclude: const [],
          transitive: transitive,
        );
        check({
          for (final d in result.unused) d.qualifiedName: d.hint,
        }).deepEquals({
          // Comments in the fixture say why the namesake of each one stays.
          'UnrelatedSuperclass.method': null,
          'UnrelatedSuperclass.getter': null,
          'UnrelatedSuperclass.setter': null,
          'UnrelatedSuperclass.field': null,
          'UnrelatedSuperclass._private': null,
          'UnrelatedSuperclass.+': null,
          'UnrelatedMixin.viaMixin': null,
          'UnrelatedClauseOnlyMixin': Verdict.namedOnlyInClausesHint,
          'UnrelatedSdkNamesakeClass.message': null,
          'UnrelatedInitializingFormalClass.message': NeverReadFields.hint,
        });
      },
    );
  }

  test(
    '`--remove` deletes the members of the unrelated classes and leaves code that compiles',
    () async {
      final copy = createTempDir();
      copyTree(.new(examplePath), copy);
      final result = await Ciach(
        .new(rootPath: copy.path, includeGlobs: fixture),
      ).run();

      removeDeclarations(result.unused, copy.path);

      final source = File(p.join(copy.path, fixture.first)).readAsStringSync();
      check(source)
        ..doesNotContain('UnrelatedClauseOnlyMixin')
        ..doesNotContain("String get message => 'message';");
      final analysis = await dartAnalyze(p.join(copy.path, 'lib', 'scenarios'));
      check(analysis.exitCode, because: '${analysis.stdout}').equals(0);
    },
  );

  /// Writes a package named `ops` with [files], by their paths in the
  /// package, scans it, and returns the package's directory and the result.
  Future<({Directory root, FinderResult result})> scan(
    Map<String, String> files, {
    List<String> exclude = const [],
  }) async {
    final root = writeTempPackage('ops', files);
    return (
      root: root,
      result: await Ciach(
        .new(rootPath: root.path, excludeGlobs: exclude),
      ).run(),
    );
  }

  test(
    'keeps an inherited implementation, also an operator, when the interface member is in a file that is not scanned',
    () async {
      final (:result, root: _) = await scan(
        const {
          'lib/src/left.dart': '''
abstract class Left {
  void method();
  Left operator +(Left other);
}
''',
          'lib/ops.dart': '''
import 'src/left.dart';

class Right {
  void method() {}
  Left operator +(Left other) => other;
}

class Both extends Right implements Left {}
''',
          'bin/main.dart': '''
import 'package:ops/ops.dart';

void main() => print([Right(), Both()]);
''',
        },
        exclude: const ['lib/src/left.dart'],
      );

      check(result.unused).isEmpty;
    },
  );

  test(
    'keeps an inherited implementation when the only direct use is in an override that is removed with a dead member',
    () async {
      // `--remove` takes `Sub.run` with the unused `Base.run`, so after round
      // 1 nothing uses `SdkSuperclass.message` directly. `SdkSubclass` still
      // needs it to implement `FormatException.message`.
      check(
        await findUnusedIn(
          library: '''
class Base {
  void run() {}
}

class Sub extends Base {
  @override
  void run() => print(SdkSuperclass('message').message);
}

class SdkSuperclass implements Exception {
  SdkSuperclass(this._message);

  final String _message;

  String get message => _message;
}

class SdkSubclass extends SdkSuperclass implements FormatException {
  SdkSubclass(super.message);

  @override
  Object? get source => null;

  @override
  int? get offset => null;
}
''',
          main: '''
import 'package:ops/ops.dart';

void main() => print([Sub(), SdkSubclass('message')]);
''',
        ),
      ).deepEquals({'Base.run'});
    },
  );

  test(
    'reports an inherited implementation with its interface member when only dead code calls it through the interface, and `--remove` leaves code that compiles',
    () async {
      final (:root, :result) = await scan(const {
        'lib/ops.dart': '''
abstract class Left {
  void method();
  void other();
}

class Right {
  void method() {}
  void other() {}
}

class Both extends Right implements Left {}

void deadCaller(Left left) => left.method();

void liveCaller(Left left) => left.other();
''',
        'bin/main.dart': '''
import 'package:ops/ops.dart';

void main() => liveCaller(Both());
''',
      });
      check({
        for (final d in result.unused)
          (d.qualifiedName, d.onlyReferencedFrom.singleOrNull?.qualifiedName),
      }).deepEquals({
        ('Left.method', 'deadCaller'),
        ('Right.method', 'deadCaller'),
        ('deadCaller', null),
      });

      removeDeclarations(result.unused, root.path);

      final analysis = await dartAnalyze(root.path);
      check(analysis.exitCode, because: '${analysis.stdout}').equals(0);
    },
  );

  test(
    'keeps a member that a mixin application class needs to implement an interface, and `--remove` leaves code that compiles',
    () async {
      final (:root, :result) = await scan(const {
        'lib/ops.dart': '''
abstract class Base {
  int run(int value);
}

class Super {
  int run(int value) => 1;
  void unused() {}
}

mixin Implementing {
  int run(int value) => 2;
  void unused() {}
}

mixin Overriding {
  int run(int value) => 3;
}

mixin Connecting implements Base {}

mixin Comparing {
  int compareTo(Object other) => 0;
}

mixin Plain {}

class FromMixin = Object with Implementing implements Base;
class FromSuperclass = Super with Plain implements Base;
class FromLaterMixin = Super with Implementing, Overriding implements Base;
class ThroughMixin = Object with Implementing, Connecting;
class Chained = FromSuperclass with Plain;
class Sdk = Object with Comparing implements Comparable<Object>;
''',
        'bin/main.dart': '''
import 'package:ops/ops.dart';

void main() {
  for (final Base base in [
    FromMixin(),
    FromSuperclass(),
    FromLaterMixin(),
    ThroughMixin(),
    Chained(),
  ]) {
    print(base.run(1));
  }
  print(Sdk());
}
''',
      });
      check(
        result.unused,
      ).qualifiedNames.deepEquals(['Super.unused', 'Implementing.unused']);

      removeDeclarations(result.unused, root.path);

      final analysis = await dartAnalyze(root.path);
      check(analysis.exitCode, because: '${analysis.stdout}').equals(0);
    },
  );

  test(
    'counts a use through one interface for the method of the same name in another interface that a class implements together with it',
    () async {
      check(
        await findUnusedIn(
          library: '''
abstract class Left {
  void method();
}

abstract class Right {
  void method();
  void unused();
}

abstract class Both implements Left, Right {}
''',
          main: '''
import 'package:ops/ops.dart';

void call(Left left) => left.method();

void types(Right right, Both both) => print([right, both]);

void main() => print([call, types]);
''',
        ),
      ).deepEquals({'Right.unused'});
    },
  );

  test(
    'with `--also overrides`, reports an unused override of a member that a package outside the analysis root declares, in a class that has a subclass',
    () async {
      final repo = createTempDir()
        ..write('outside/pubspec.yaml', 'name: outside\n')
        ..write('outside/lib/outside.dart', '''
abstract class Hooked {
  void hook();
}
''')
        ..write('app/pubspec.yaml', 'name: app\n')
        ..write(
          'app/.dart_tool/package_config.json',
          packageConfig({'app': '.', 'outside': '../outside'}),
        )
        ..write('app/lib/app.dart', '''
import 'package:outside/outside.dart';

class Base implements Hooked {
  @override
  void hook() {}
}

class Sub extends Base {}

void main() => print(Sub());
''');

      final result = await Ciach(
        .new(rootPath: p.join(repo.path, 'app'), skipOverrides: false),
      ).run();

      check(result.unused).qualifiedNames.deepEquals(['Base.hook']);
    },
  );
}
