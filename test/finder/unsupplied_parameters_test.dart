/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/settle/unused_parameters.dart';
import 'package:test/scaffolding.dart';

import '../support/example_package.dart';
import '../support/temp_package.dart';

/// Runs the finder on `example/lib/scenarios/unsupplied_parameters.dart`,
/// whose comments say which parameters are reported, and on small packages for
/// the cases that need several files.
void main() {
  Future<Iterable<UnusedDeclaration>> unsupplied(FinderOptions options) async =>
      (await Ciach(options).run()).unused.where(
        (finding) => finding.hint == UnusedParameters.unsuppliedHint,
      );

  /// The parameters that no call passes in a package with [files].
  Future<Set<String>> unsuppliedIn(
    Map<String, String> files, {
    bool includePublic = true,
    List<String> exportedPackages = const [],
    List<String> excludeGlobs = const [],
    Set<SymbolKind> kinds = FinderOptions.defaultKinds,
  }) async => {
    for (final finding in await unsupplied(
      .new(
        rootPath: writeTempPackage('unsupplied', files).path,
        includePublic: includePublic,
        exportedPackages: exportedPackages,
        excludeGlobs: excludeGlobs,
        kinds: kinds,
      ),
    ))
      finding.qualifiedName,
  };

  test(
    'reports the optional parameters that no call passes as report-only',
    () async {
      await resolveExample();

      final findings = await unsupplied(
        .new(
          rootPath: examplePath,
          includeGlobs: const ['lib/scenarios/unsupplied_parameters.dart'],
        ),
      );

      check({
        for (final finding in findings)
          (finding.qualifiedName, finding.kind, finding.removalBlocked),
      }).deepEquals({
        for (final name in [
          'show.indent',
          'count.last',
          'run.onDone',
          'nest.depth',
          'Circle.new.color',
          'Circle.wide.width',
          'Circle.area.scale',
          'Circle.describe.name',
          'Box.new.height',
          'Box.new.unit',
          'Brush.new._depth',
          'Repeating.repeated.separator',
        ])
          (name, parameterKind, true),
      });
    },
  );

  test('leaves out the parameters of a function that nothing calls', () async {
    check(
      await unsuppliedIn(
        {
          'lib/a.dart': '''
void uncalled({int a = 1}) => print(a);

void called({int b = 1}) => print(b);

void main() => called();
''',
        },
        kinds: const {parameterKind},
      ),
    ).deepEquals({'called.b'});
  });

  test('counts a call through `dynamic` in another file', () async {
    check(
      await unsuppliedIn({
        'lib/player.dart': '''
class Player {
  void play({int speed = 1}) => print(speed);
  void stop({int delay = 1}) => print(delay);
}
''',
        'bin/main.dart': '''
import 'package:unsupplied/player.dart';

void main() {
  Player()
    ..play()
    ..stop();
  final dynamic player = Player();
  player?.play(speed: 2);
}
''',
      }),
    ).deepEquals({'Player.stop.delay'});
  });

  test('counts the calls in tests and in generated files', () async {
    check(
      await unsuppliedIn({
        'lib/a.dart': '''
part 'a.g.dart';

void f({int fromTest = 1, int fromGenerated = 1, int never = 1}) =>
    print(fromTest + fromGenerated + never);
''',
        'lib/a.g.dart': '''
// GENERATED CODE - DO NOT MODIFY BY HAND
part of 'a.dart';

void generated() => f(fromGenerated: 2);
''',
        'test/a_test.dart': '''
import 'package:unsupplied/a.dart';

void main() => f(fromTest: 2);
''',
      }),
    ).deepEquals({'f.never'});
  });

  // The server sends no outline of a file that isn't opened, so a run that
  // waited for one would take minutes.
  test(
    'counts the uses of a class in a file that the run leaves out',
    () async {
      check(
        await unsuppliedIn(
          {
            'lib/speaker.dart': '''
class Speaker {
  Speaker({int volume = 1, int pitch = 1}) {
    print(volume + pitch);
  }
}

class Copied {
  Copied({int volume = 1}) {
    print(volume);
  }
}

class Generic<T> {
  Generic({int volume = 1}) {
    print(volume);
  }
}

class Extended {
  Extended({int volume = 1}) {
    print(volume);
  }
}

void main() {
  Speaker();
  Copied();
  Generic<int>();
  Extended();
}
''',
            'lib/excluded.dart': '''
import 'package:unsupplied/speaker.dart' as prefix;
import 'package:unsupplied/speaker.dart';

mixin Loud {}

class LoudCopied = prefix.Copied with Loud;

abstract class LoudGeneric = Generic<int> with Loud;

class LoudExtended extends Extended with Loud {
  LoudExtended() : super();
}

void speak() => prefix.Speaker(volume: 2);
''',
          },
          excludeGlobs: const ['lib/excluded.dart'],
        ),
      ).deepEquals({'Speaker.new.pitch', 'Extended.new.volume'});
    },
    timeout: const .new(.new(minutes: 1)),
  );

  test('leaves out the variants of a conditional import', () async {
    check(
      await unsuppliedIn({
        'lib/stub.dart': 'void open({int mode = 0}) => print(mode);\n',
        'lib/io.dart': '''
void open({int mode = 0}) => print(mode);

void reopen() => open();
''',
        'bin/main.dart': '''
import 'package:unsupplied/stub.dart'
    if (dart.library.io) 'package:unsupplied/io.dart';

void main() => open(mode: 1);
''',
      }),
    ).isEmpty;
  });

  const api = {
    'lib/api.dart': '''
void exported({int a = 1}) => print(a);

void _private({int b = 1}) => print(b);

void main() {
  exported();
  _private();
}
''',
  };

  test('with `--no-public`, reports only those of private functions', () async {
    check(
      await unsuppliedIn(api, includePublic: false),
    ).deepEquals({'_private.b'});
  });

  test('leaves out what an exported package exports', () async {
    check(
      await unsuppliedIn(api, exportedPackages: const ['.']),
    ).deepEquals({'_private.b'});
  });
}
