/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:ciach/src/settle/never_read_fields.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/copy_tree.dart';
import '../support/dart_analyze.dart';
import '../support/package_config.dart';
import '../support/temp_package.dart';

void main() {
  final fixturePath = p.join(Directory.current.path, 'example');
  const fixture = [
    'lib/scenarios/inherited_implementations.dart',
    'lib/scenarios/inherited_implementations_uses.dart',
  ];

  Future<FinderResult> run(String rootPath, {bool transitive = true}) => Ciach(
    .new(rootPath: rootPath, includeGlobs: fixture, transitive: transitive),
  ).run();

  /// The fixture's findings: the members of the unrelated classes.
  const expected = {
    (name: 'UnrelatedSuperclass.method', hint: null),
    (name: 'UnrelatedSuperclass.getter', hint: null),
    (name: 'UnrelatedSuperclass.setter', hint: null),
    (name: 'UnrelatedSuperclass.field', hint: null),
    (name: 'UnrelatedSuperclass._private', hint: null),
    (name: 'UnrelatedSuperclass.+', hint: null),
    (name: 'UnrelatedMixin.viaMixin', hint: null),
    (name: 'UnrelatedClauseOnlyMixin', hint: Verdict.namedOnlyInClausesHint),
    (name: 'UnrelatedSdkNamesakeClass.message', hint: null),
    (
      name: 'UnrelatedInitializingFormalClass.message',
      hint: NeverReadFields.hint,
    ),
  };

  /// Returns the name and the hint of each of [unused].
  Set<({String name, String? hint})> namesAndHints(
    List<UnusedDeclaration> unused,
  ) => {for (final d in unused) (name: d.qualifiedName, hint: d.hint)};

  group(
    'a member that a class inherits as the implementation of an interface member',
    () {
      late Set<({String name, String? hint})> findings;

      setUpAll(() async {
        findings = namesAndHints((await run(fixturePath)).unused);
      });

      /// Returns the findings for the declarations named [names].
      Set<({String name, String? hint})> findingsAmong(Set<String> names) =>
          findings.where((finding) => names.contains(finding.name)).toSet();

      test(
        'is never reported, while the members of the same names in unrelated classes are',
        () {
          expect(findings, expected);
        },
      );

      test(
        'is kept when it is a method, getter, setter or field of a superclass',
        () {
          expect(
            findingsAmong({
              for (final type in [
                'ImplementingSuperclass',
                'UnrelatedSuperclass',
              ])
                for (final member in ['method', 'getter', 'setter', 'field'])
                  '$type.$member',
            }),
            {
              (name: 'UnrelatedSuperclass.method', hint: null),
              (name: 'UnrelatedSuperclass.getter', hint: null),
              (name: 'UnrelatedSuperclass.setter', hint: null),
              (name: 'UnrelatedSuperclass.field', hint: null),
            },
          );
        },
      );

      test(
        'is kept when it is private and the interface is in the same library',
        () {
          expect(
            findingsAmong({
              'ImplementingSuperclass._private',
              'UnrelatedSuperclass._private',
            }),
            {(name: 'UnrelatedSuperclass._private', hint: null)},
          );
        },
      );

      test('is kept when it is a method of a mixin', () {
        expect(
          findingsAmong({
            'ImplementingMixin.viaMixin',
            'UnrelatedMixin.viaMixin',
          }),
          {(name: 'UnrelatedMixin.viaMixin', hint: null)},
        );
      });

      test(
        'keeps the mixin that declares it when only a `with` clause names the mixin',
        () {
          expect(
            findingsAmong({
              'ClauseOnlyMixin',
              'ClauseOnlyMixin.scope',
              'UnrelatedClauseOnlyMixin',
              'UnrelatedClauseOnlyMixin.scope',
            }),
            {
              (
                name: 'UnrelatedClauseOnlyMixin',
                hint: Verdict.namedOnlyInClausesHint,
              ),
            },
          );
        },
      );

      test('is kept when the SDK declares the interface member', () {
        expect(
          findingsAmong({
            'SdkInterfaceSuperclass.message',
            'UnrelatedSdkNamesakeClass.message',
          }),
          {(name: 'UnrelatedSdkNamesakeClass.message', hint: null)},
        );
      });

      test('is kept when it is a field that an initializing formal sets', () {
        expect(
          findingsAmong({
            'InitializingFormalSuperclass.message',
            'UnrelatedInitializingFormalClass.message',
          }),
          {
            (
              name: 'UnrelatedInitializingFormalClass.message',
              hint: NeverReadFields.hint,
            ),
          },
        );
      });

      test('is kept when it is an operator', () {
        expect(
          findingsAmong({'ImplementingSuperclass.+', 'UnrelatedSuperclass.+'}),
          {(name: 'UnrelatedSuperclass.+', hint: null)},
        );
      });
    },
  );

  test(
    '`--remove` deletes the members of the unrelated classes and leaves code that compiles',
    () async {
      final copy = Directory.systemTemp.createTempSync(
        'ciach_inherited_implementations_',
      );
      addTearDown(() => copy.deleteSync(recursive: true));
      copyTree(.new(fixturePath), copy);

      removeDeclarations((await run(copy.path)).unused, copy.path);

      final source = File(p.join(copy.path, fixture.first)).readAsStringSync();
      expect(source, isNot(contains('UnrelatedClauseOnlyMixin')));
      expect(source, isNot(contains("String get message => 'message';")));
      final analysis = await dartAnalyze(p.join(copy.path, 'lib', 'scenarios'));
      expect(analysis.exitCode, 0, reason: '${analysis.stdout}');
    },
  );

  test(
    'with `--no-transitive`, reports only the members of the unrelated classes',
    () async {
      expect(
        namesAndHints((await run(fixturePath, transitive: false)).unused),
        expected,
      );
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

  /// Returns the names that a scan reports in a package made of [library] in
  /// `lib/ops.dart` and [main] in `bin/main.dart`.
  Future<Set<String>> findUnusedIn({
    required String library,
    required String main,
  }) async => (await scan({
    'lib/ops.dart': library,
    'bin/main.dart': main,
  })).result.unused.map((d) => d.qualifiedName).toSet();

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

      expect(result.unused, isEmpty);
    },
  );

  test(
    'keeps an inherited implementation when the only direct use is in an override that is removed with a dead member',
    () async {
      // `--remove` takes `Sub.run` with the unused `Base.run`, so after round
      // 1 nothing uses `SdkSuperclass.message` directly. `SdkSubclass` still
      // needs it to implement `FormatException.message`.
      final (:result, root: _) = await scan(const {
        'lib/ops.dart': '''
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
        'bin/main.dart': '''
import 'package:ops/ops.dart';

void main() => print([Sub(), SdkSubclass('message')]);
''',
      });

      expect(result.unused.map((d) => d.qualifiedName), ['Base.run']);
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
      expect(
        {
          for (final d in result.unused)
            (d.qualifiedName, d.onlyReferencedFrom.singleOrNull?.qualifiedName),
        },
        {
          ('Left.method', 'deadCaller'),
          ('Right.method', 'deadCaller'),
          ('deadCaller', null),
        },
      );

      removeDeclarations(result.unused, root.path);

      final analysis = await dartAnalyze(root.path);
      expect(analysis.exitCode, 0, reason: '${analysis.stdout}');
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
      expect(result.unused.map((d) => d.qualifiedName), [
        'Super.unused',
        'Implementing.unused',
      ]);

      removeDeclarations(result.unused, root.path);

      final analysis = await dartAnalyze(root.path);
      expect(analysis.exitCode, 0, reason: '${analysis.stdout}');
    },
  );

  test(
    'counts a use through one interface for the method of the same name in another interface that a class implements together with it',
    () async {
      expect(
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
        {'Right.unused'},
      );
    },
  );

  test(
    'with `--also overrides`, reports an unused override of a member that a package outside the analysis root declares, in a class that has a subclass',
    () async {
      final repo = Directory.systemTemp.createTempSync('ciach_outside_');
      addTearDown(() => repo.deleteSync(recursive: true));
      for (final MapEntry(key: path, value: contents) in {
        'outside/pubspec.yaml': 'name: outside\n',
        'outside/lib/outside.dart': '''
abstract class Hooked {
  void hook();
}
''',
        'app/pubspec.yaml': 'name: app\n',
        'app/.dart_tool/package_config.json': packageConfig({
          'app': '.',
          'outside': '../outside',
        }),
        'app/lib/app.dart': '''
import 'package:outside/outside.dart';

class Base implements Hooked {
  @override
  void hook() {}
}

class Sub extends Base {}

void main() => print(Sub());
''',
      }.entries) {
        File(p.join(repo.path, path))
          ..createSync(recursive: true)
          ..writeAsStringSync(contents);
      }

      final result = await Ciach(
        .new(rootPath: p.join(repo.path, 'app'), skipOverrides: false),
      ).run();

      expect(result.unused.map((d) => d.qualifiedName), ['Base.hook']);
    },
  );
}
