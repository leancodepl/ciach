/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/collect/exposed_types.dart';
import 'package:ciach/src/collect/top_level_name.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/temp_dir.dart';

/// Reads which private types a public declaration exposes, as the analysis
/// server shows the library.
void main() {
  late Directory tempDir;
  late LspClient client;
  var libraries = 0;

  setUpAll(() async {
    tempDir = createTempDir();
    client = await LspClient.start();
    addTearDown(client.dispose);
    await client.initialize(tempDir.uri);
    await client.waitForAnalysisComplete();
  });

  /// Writes [files], by name, into a new directory, opens them in the server,
  /// and returns what `ExposedTypes.of` reads for the first of them.
  Future<Map<String, ExposedMembers>> exposedIn(
    Map<String, String> files,
  ) async {
    final dir = Directory(p.join(tempDir.path, 'lib${libraries++}'))
      ..createSync();
    final sources = {
      for (final MapEntry(key: name, value: source) in files.entries)
        p.join(dir.path, name): source,
    };
    for (final MapEntry(key: path, value: source) in sources.entries) {
      File(path).writeAsStringSync(source);
      client.didOpen(File(path).uri, source);
    }
    final library = sources.keys.first;
    final unit = await client.outline(File(library).uri);
    return await ExposedTypes(client, .new()).of(library, unit);
  }

  test('`nameIn` finds the library of a part once for all its names', () {
    final library = p.join(tempDir.path, 'library.dart');
    final part = File(p.join(tempDir.path, 'part.dart'))
      ..writeAsStringSync("part of 'library.dart';");
    final exposedTypes = ExposedTypes(client, .new());
    final names = [exposedTypes.nameIn(part.path, '_A')];
    part.deleteSync();
    names.add(exposedTypes.nameIn(part.path, '_B'));

    check(names).deepEquals([
      TopLevelName('_A', library: library),
      TopLevelName('_B', library: library),
    ]);
  });

  test('a supertype of a public class exposes its instance members', () async {
    check(
      await exposedIn({
        'a.dart': '''
class _Root {}
class _Base extends _Root {}
class Circle extends _Base {}
''',
      }),
    ).deepEquals({
      '_Root': ExposedMembers.instance,
      '_Base': ExposedMembers.instance,
    });
  });

  test('a type alias of a class or an enum exposes all its members', () async {
    check(
      await exposedIn({
        'a.dart': '''
class _Aliased {}
enum _Level { low }
typedef Alias = _Aliased;
typedef Level = _Level;
''',
      }),
    ).deepEquals({
      '_Aliased': ExposedMembers.all,
      '_Level': ExposedMembers.all,
    });
  });

  test(
    'a type alias exposes all the members of a type that a public function exposed first',
    () async {
      check(
        await exposedIn({
          'a.dart': '''
class _Shared {}
_Shared make() => _Shared();
typedef Shared = _Shared;
''',
        }),
      ).deepEquals({'_Shared': ExposedMembers.all});
    },
  );

  test(
    'a type alias that names the type only as a type argument exposes its instance members',
    () async {
      check(
        await exposedIn({
          'a.dart': '''
class _Crate {}
class _Visited {}
typedef Stock = List<_Crate>;
typedef Visit = void Function(_Visited);
''',
        }),
      ).deepEquals({
        '_Crate': ExposedMembers.instance,
        '_Visited': ExposedMembers.instance,
      });
    },
  );

  test(
    'a public function exposes its return type, and that type its getter type',
    () async {
      check(
        await exposedIn({
          'a.dart': '''
_Tool makeTool() => _Tool();
class _Tool {
  _Part get part => _Part();
  _Hidden get _hidden => _Hidden();
}
class _Part {}
class _Hidden {}
''',
        }),
      ).deepEquals({
        '_Tool': ExposedMembers.instance,
        '_Part': ExposedMembers.instance,
      });
    },
  );

  test('a public variable exposes the types of its inferred type', () async {
    check(
      await exposedIn({
        'a.dart': '''
final items = [_Item()];
class _Item {}
''',
      }),
    ).deepEquals({'_Item': ExposedMembers.instance});
  });

  test(
    'a bound exposes a type only when the class uses its type parameter',
    () async {
      check(
        await exposedIn({
          'a.dart': '''
class _Unused {}
class _Held {}
class Circle<T extends _Unused> {}
class Holder<T extends _Held> {
  T? held;
}
''',
        }),
      ).deepEquals({'_Held': ExposedMembers.instance});
    },
  );

  test('a concrete class exposes the types that it implements, and an '
      'extension does not expose its `on` type', () async {
    check(
      await exposedIn({
        'a.dart': '''
class _Gauge {
  void calibrate() {}
}
class Ruler implements _Gauge {
  @override
  void calibrate() {}
}
class _Extended {}
extension Doubling on _Extended {}
''',
      }),
    ).deepEquals({'_Gauge': ExposedMembers.instance});
  });

  test('a body and a private declaration expose nothing', () async {
    check(
      await exposedIn({
        'a.dart': '''
void run() => _InBody();
_Private _make() => _Private();
class _InBody {}
class _Private {}
''',
      }),
    ).isEmpty;
  });

  test(
    'a public declaration whose signature lets a caller receive any type exposes the types that its body names',
    () async {
      check(
        await exposedIn({
          'a.dart': '''
untyped() => _Untyped();
void callBack(cb) => cb(_Argument());
Function closure() => () => _Closure();
T generic<T>() => _Generic() as T;
dynamic variable = _Variable();
class Box<T> {
  T get held => _Held() as T;
}
class Pub {
  get untypedGetter => _Getter();
}
class _Untyped {}
class _Argument {}
class _Closure {}
class _Generic {}
class _Variable {}
class _Held {}
class _Getter {}
''',
        }),
      ).deepEquals({
        for (final type in [
          '_Untyped',
          '_Argument',
          '_Closure',
          '_Generic',
          '_Variable',
          '_Held',
          '_Getter',
        ])
          type: ExposedMembers.instance,
      });
    },
  );

  test(
    'a typed body, an `Object` return type and the arguments of an enum value expose nothing',
    () async {
      check(
        await exposedIn({
          'a.dart': '''
int typed() => _InTypedBody().hashCode;
Object object() => _AsObject();
enum Level {
  low(_InArgument());

  const Level(this.value);
  final Object value;
}
class _InTypedBody {}
class _AsObject {}
class _InArgument {
  const _InArgument();
}
''',
        }),
      ).isEmpty;
    },
  );

  test('a subtype in a part file exposes a type of the library', () async {
    check(
      await exposedIn({
        'a.dart': '''
part 'a_part.dart';
class _InPart {}
''',
        'a_part.dart': '''
part of 'a.dart';
class FromPart extends _InPart {}
''',
      }),
    ).deepEquals({'_InPart': ExposedMembers.instance});
  });

  test(
    'every private type is exposed in full when the library is unknown',
    () async {
      check(
        await exposedIn({
          'a.dart': '''
part of 'b.dart';
class _Kept {}
''',
          'b.dart': "part of 'a.dart';",
        }),
      ).deepEquals({'_Kept': ExposedMembers.all});
    },
  );
}
