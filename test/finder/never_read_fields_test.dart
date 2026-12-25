/*
 * AI-Provenance:
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/settle/never_read_fields.dart';
import 'package:ciach/src/settle/unused_parameters.dart';
import 'package:test/scaffolding.dart';

import '../support/example_package.dart';
import '../support/package_config.dart';
import '../support/temp_package.dart';

/// Runs the finder on `example/lib/scenarios/never_read_fields.dart`, whose
/// comments say which fields are reported, and on small packages for the cases
/// that need several files.
void main() {
  /// The findings of a run on a package with [files].
  Future<FinderResult> runOn(
    Map<String, String> files, {
    bool includePublic = true,
    bool transitive = true,
    List<String> exportedPackages = const [],
    List<String> excludeGlobs = const [],
    Set<SymbolKind> kinds = FinderOptions.defaultKinds,
  }) => Ciach(
    .new(
      rootPath: writeTempPackage('never_read', files).path,
      includePublic: includePublic,
      transitive: transitive,
      exportedPackages: exportedPackages,
      excludeGlobs: excludeGlobs,
      kinds: kinds,
    ),
  ).run();

  Set<String> neverRead(FinderResult result) => {
    for (final finding in result.unused)
      if (finding.hint == NeverReadFields.hint) finding.qualifiedName,
  };

  test('reports the fields that nothing reads as report-only', () async {
    await resolveExample();

    final result = await Ciach(
      .new(
        rootPath: examplePath,
        includeGlobs: const ['lib/scenarios/never_read_fields.dart'],
      ),
    ).run();

    check({
      for (final finding in result.unused)
        if (finding.kind == .field)
          (finding.qualifiedName, finding.hint, finding.removalBlocked),
    }).deepEquals({
      for (final name in [
        'Person.middleName',
        'Person.suffix',
        'Counter.initial',
        'Counter.copied',
        'Counter.assigned',
        'Counter.added',
        'Counter.incremented',
        'Counter.cascaded',
        'Counter.self',
        'Counter.shared',
        'Shape.kind',
        'Page.title',
        'Panel.theme',
        'Message.level',
        'Documented.linked',
        'Client.retries',
      ])
        (name, NeverReadFields.hint, true),
    });
  });

  test('reports the field, not its parameter that no call passes', () async {
    final result = await runOn({
      'lib/a.dart': '''
class Client {
  Client({this.retries = 3, this.timeout = 1});

  final int retries;
  final int timeout;
}

void main() => print(Client().timeout);
''',
    });

    check({
      for (final finding in result.unused)
        (finding.qualifiedName, finding.hint),
    }).deepEquals({
      ('Client.retries', NeverReadFields.hint),
      ('Client.new.timeout', UnusedParameters.unsuppliedHint),
    });
  });

  test('counts the reads in tests, generated and other files', () async {
    check(
      neverRead(
        await runOn({
          'lib/a.dart': '''
part 'a.g.dart';

class Config {
  Config(this.tested, this.encoded, this.imported, this.never);

  final int tested;
  final int encoded;
  final int imported;
  final int never;
}
''',
          'lib/a.g.dart': '''
// GENERATED CODE - DO NOT MODIFY BY HAND
part of 'a.dart';

Map<String, Object?> toJson(Config config) => {'encoded': config.encoded};
''',
          'analysis_options.yaml': '''
analyzer:
  exclude: ['**/*.g.dart']
''',
          'bin/main.dart': '''
import 'package:never_read/a.dart';

void main() => print(Config(1, 2, 3, 4).imported);
''',
          'test/a_test.dart': '''
import 'package:never_read/a.dart';

void main() => print(Config(1, 2, 3, 4).tested);
''',
        }),
      ),
    ).deepEquals({'Config.never'});
  });

  test(
    'counts a read in an excluded file that does not name the unexported type of the field',
    () async {
      final result = await runOn(
        {
          'lib/src/counter.dart': '''
class Counter {
  Counter(this.read, this.unread);

  final int read;
  final int unread;
}
''',
          'bin/make.dart': '''
import 'package:never_read/src/counter.dart';

Counter make() => Counter(1, 2);
''',
          'bin/main.dart': '''
import 'make.dart';

void main() => print(make().read);
''',
        },
        exportedPackages: const ['**'],
        excludeGlobs: const ['bin/**'],
      );

      check(neverRead(result)).deepEquals({'Counter.unread'});
    },
  );

  test('leaves out a library whose generated part is missing', () async {
    const model = '''
class User {
  User(this.name);

  final String name;
}
''';

    check(
      neverRead(
        await runOn({
          'lib/generated.dart': "part 'generated.g.dart';\n$model",
          'lib/library.dart': '''
library named;

part 'part.dart';
part 'library.g.dart';
''',
          'lib/part.dart':
              'part of named;\n${model.replaceAll('User', 'InPart')}',
          'lib/plain.dart': model.replaceAll('User', 'Plain'),
          'bin/main.dart': '''
import 'package:never_read/generated.dart';
import 'package:never_read/library.dart';
import 'package:never_read/plain.dart';

void main() => print([User('a'), InPart('a'), Plain('a')]);
''',
        }),
      ),
    ).deepEquals({'Plain.name'});
  });

  test(
    'counts a read through `dynamic` where the analysis root skips the package',
    () async {
      final root = writeTempPackage('never_read', {
        'build/.dart_tool/package_config.json': packageConfig({'nested': '.'}),
        'build/pubspec.yaml': 'name: nested\n',
        'build/lib/a.dart': '''
class Player {
  Player(this.volume);

  final int volume;
}

void show(dynamic player) => print(player.volume);

void main() => show(Player(1));
''',
      }).path;

      final result = await Ciach(
        .new(rootPath: '$root/build', analysisRootPath: root),
      ).run();

      check(neverRead(result)).isEmpty;
    },
  );

  test('counts a read through `dynamic` in another file', () async {
    check(
      neverRead(
        await runOn({
          'lib/player.dart': '''
class Player {
  Player(this.speed, this.volume);

  final int speed;
  final int volume;
}
''',
          'bin/main.dart': '''
import 'package:never_read/player.dart';

void main() {
  final dynamic player = Player(1, 2);
  print(player.speed);
}
''',
        }),
      ),
    ).deepEquals({'Player.volume'});
  });

  test('leaves out the variants of a conditional import', () async {
    const variant = '''
class Socket {
  Socket(this.port);

  final int port;
}
''';

    check(
      neverRead(
        await runOn({
          'lib/stub.dart': variant,
          'lib/io.dart': variant,
          'bin/main.dart': '''
import 'package:never_read/stub.dart'
    if (dart.library.io) 'package:never_read/io.dart';

void main() => print(Socket(1));
''',
        }),
      ),
    ).isEmpty;
  });

  test(
    'leaves out the fields of each object that an annotation holds',
    () async {
      check(
        neverRead(
          await runOn({
            'lib/a.dart': '''
class Tag {
  const Tag(this.label);

  final String label;
}

class SubTag extends Tag {
  const SubTag(super.label);
}

class Tags {
  static const main = Named('main');
}

class Named {
  const Named(this.id);

  final String id;
}

class RouteDef {
  const RouteDef(this.path);

  final String path;
}

class Routes {
  const Routes(this.all);

  final List<RouteDef> all;
}

enum Scope {
  app(1);

  const Scope(this.code);

  final int code;
}

class InScope {
  const InScope(this.scope);

  final Scope scope;
}

class Aliased {
  const Aliased(this.key);

  final String key;
}

const _aliased = Aliased('a');
const aliased = _aliased;

class Renamed {
  const Renamed(this.title);

  final String title;
}

typedef NewName = Renamed;

class ByDefault {
  const ByDefault({this.named = const Named2(1)});

  final Named2 named;
}

class Named2 {
  const Named2(this.order);

  final int order;
}

class ByInitializer {
  const ByInitializer() : first = const InFirst(1);

  final InFirst first;
  final InSecond second = const InSecond(1);
}

class InFirst {
  const InFirst(this.one);

  final int one;
}

class InSecond {
  const InSecond(this.two);

  final int two;
}

class Unannotated {
  const Unannotated([this.part = const InUnannotated(1)]);

  final InUnannotated part;
}

class InUnannotated {
  const InUnannotated(this.three);

  final int three;
}

class Value {
  const Value(this.amount);

  final int amount;
}

const value = Value(1);

@SubTag('a')
@Tags.main
@Routes([RouteDef('/')])
@InScope(.app)
@aliased
@NewName('a')
@ByDefault()
@ByInitializer()
void main() => print([value, const Unannotated()]);
''',
          }),
        ),
      ).deepEquals({'Value.amount', 'InUnannotated.three', 'Unannotated.part'});
    },
  );

  const readByDeadCode = {
    'lib/a.dart': '''
class Point {
  Point(this.x);

  final int x;

  int doubled() => x * 2;
}

void main() => print(Point(1));
''',
  };

  test('leaves out the reads in dead code', () async {
    check(neverRead(await runOn(readByDeadCode))).deepEquals({'Point.x'});
  });

  test('with `--no-transitive`, counts the reads in dead code', () async {
    check(neverRead(await runOn(readByDeadCode, transitive: false))).isEmpty;
  });

  const api = {
    'lib/api.dart': '''
class Exported {
  Exported(this.public, this._private);

  final int public;
  final int _private;
}

void main() => print(Exported(1, 2));
''',
  };

  test('with `--no-public`, reports only the private fields', () async {
    check(
      neverRead(await runOn(api, includePublic: false)),
    ).deepEquals({'Exported._private'});
  });

  test('leaves out what an exported package exports', () async {
    check(
      neverRead(await runOn(api, exportedPackages: const ['.'])),
    ).deepEquals({'Exported._private'});
  });

  test('reports nothing without the kind `field`', () async {
    check(neverRead(await runOn(api, kinds: const {.class$}))).isEmpty;
  });
}
