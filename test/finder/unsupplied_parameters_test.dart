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
          'Pentagon.computed.edge',
          'Hexagon.redirected.depth',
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

  test('reads the calls inside an interpolated string', () async {
    check(
      await unsuppliedIn({
        'lib/a.dart': r'''
String only({int len = 1}) => '$len';
String empty({int len = 1}) => '$len';
String first(String x, {int len = 1, int max = 1}) => '$x$len$max';
String last(String x, {int len = 1, int max = 1}) => '$x$len$max';
String outer(String x, {int len = 1}) => '$x$len';
String inner({int len = 1, int max = 1}) => '$len$max';
String positional(String x, [int len = 1, int max = 1]) => '$x$len$max';
String multiline({int len = 1, int max = 1}) => '$len$max';
String adjacent({int len = 1, int max = 1}) => '$len$max';
String brackets(List<int> x, {int len = 1, int max = 1}) => '$x$len$max';
String closure(void Function() x, {int len = 1}) => '$x$len';
String getter({int len = 1}) => '$len';
String get text => getter();
''',
        'bin/main.dart': r'''
import 'package:unsupplied/a.dart';

void main() {
  print('${only(len: 2)}');
  print('${empty()} ${text} $text len: 2');
  print('${first(len: 2, 'x')}');
  print("${last('x', max: 2)}");
  print('${outer('${inner(len: 2)}')}');
  print('a ${positional('x', 2)} b');
  print("""
${multiline(
    len: 2,
  )}
max: 2
""");
  print('a' 'b ${adjacent(len: 2)}' r'${adjacent(max: 2)}');
  print('${brackets([], len: 2)}');
  print('${closure(() {})}');
}
''',
      }),
    ).deepEquals({
      'empty.len',
      'first.max',
      'last.len',
      'outer.len',
      'inner.max',
      'positional.max',
      'multiline.max',
      'adjacent.max',
      'brackets.max',
      'closure.len',
      'getter.len',
    });
  });

  test(
    'reads the names of the arguments next to a comment, an empty literal or a function',
    () async {
      check(
        await unsuppliedIn({
          'lib/a.dart': '''
void line({int a = 1, int never = 1}) => print(a + never);
void block({int a = 1, int never = 1}) => print(a + never);
void doc({int a = 1, int never = 1}) => print(a + never);
void beforeColon({int a = 1, int never = 1}) => print(a + never);
void onlyComment({int never = 1}) => print(never);
void list(List<int> x, {int a = 1, int never = 1}) => print([x, a, never]);
void map(Map<int, int> x, {int a = 1, int never = 1}) => print([x, a, never]);
void record(() x, {int a = 1, int never = 1}) => print([x, a, never]);
void function(void Function() x, {int a = 1, int never = 1}) =>
    print([x, a, never]);
void namedEmpty({List<int> a = const [1], int never = 1}) => print([a, never]);
void nested(Object x, {int a = 1}) => print([x, a]);
int inner({int a = 1}) => a;
void field(({int a}) x, {int a = 1}) => print([x, a]);
void positional(List<int> x, [int a = 1]) => print([x, a]);
void mixed(List<int> x, {int never = 1}) => print([x, never]);
void commented(int x, [int a = 1, int never = 1]) => print([x, a, never]);
''',
          'bin/main.dart': '''
import 'package:unsupplied/a.dart';

void main() {
  line(
    // never: 2, (
    a: 2, // never: 3
  );
  block(/* never: 2, ) */ a: 2 /* , never: 3 */);
  doc(
    /// The [never] of `doc(never: 2)`.
    a: 2,
  );
  beforeColon(a /* never: */ : /* , */ 2);
  onlyComment(/* never: 2 */);
  list([], a: 2);
  map({}, a: 2);
  record((), a: 2);
  function(() {}, a: 2);
  namedEmpty(a: []);
  nested([inner(a: 2) /* a: 2 */]);
  field((a: 2) /* a: 2 */);
  positional([]);
  mixed([]);
  commented(1, /* 2, 3 */ 2 // , 3
  );
}
''',
        }),
      ).deepEquals({
        'line.never',
        'block.never',
        'doc.never',
        'beforeColon.never',
        'onlyComment.never',
        'list.never',
        'map.never',
        'record.never',
        'function.never',
        'namedEmpty.never',
        'nested.a',
        'field.a',
        'positional.a',
        'mixed.never',
        'commented.never',
      });
    },
  );

  test('reads a parameter list that has comments', () async {
    check(
      await unsuppliedIn({
        'lib/a.dart': '''
void named(
  int x, { // }, int other = 1
  int a = 1, // int b = 1,
  /// The [never] of `named(never: 2)`.
  int never = 1 /* ) */,
  /* required */ int last = 1, // ]
}) => print([x, a, never, last]);

void positional(/* ( */ int x, /* { */ [int a = 1, /* , */ int never = 1] /**/) =>
    print([x, a, never]);

void needed({/* int a = 1, */ required int b, /* c */ int never = 1}) =>
    print([b, never]);

class A {
  A({
    // The color.
    this.color = 1, // this.never = 1
    this.never = 1,
  });
  final int color;
  final int never;
  int get sum => color + never;
}
''',
        'bin/main.dart': '''
import 'package:unsupplied/a.dart';

void main() {
  named(1, a: 2);
  positional(1, 2);
  needed(b: 1);
  print(A(color: 2).sum);
}
''',
      }),
    ).deepEquals({
      'named.never',
      'named.last',
      'positional.never',
      'needed.never',
      'A.new.never',
    });
  });

  test('counts an argument after strings that look like a comment', () async {
    check(
      await unsuppliedIn({
        'lib/a.dart': '''
bool log(String url, [int level = 0]) => level > url.length;
''',
        'bin/main.dart': r'''
import 'package:unsupplied/a.dart';

void main(List<String> args) {
  final path = args.first;
  if (args.length > 1) {
    print('${path.replaceAll(r'\', '/')}');
  } else if (log('http://x', 2)) {
    print('logged');
  }
}
''',
      }),
    ).isEmpty;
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

  test(
    'finishes when constructors redirect to each other, which is an error',
    () async {
      check(
        await unsuppliedIn({
          'lib/a.dart': '''
class A {
  A.first({int a = 1}) : this.second(a: a);
  A.second({int a = 1}) : this.first(a: a);
  A.third({int a = 1}) : this.first(a: a);
}

void main() => A.third();
''',
        }),
      ).deepEquals({'A.third.a'});
    },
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
