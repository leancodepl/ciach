@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:ciach/src/finder.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Leaving out the exported API depends on the package layout, so this builds
/// a package:
/// - `lib/exported_pkg.dart`, a public library exporting `lib/src/api.dart`;
/// - `lib/src/api.dart`, whose signatures each let other packages reach one
///   type of `lib/src/types.dart` in a different way;
/// - `lib/src/types.dart`, not exported, where each type has a `…Dead`
///   member;
/// - `bin/` and `test/`, which no other package can import.
///
/// With the package in `exportedPackages`, a type's members are kept only when
/// other packages can reach the type through an exported signature.
void main() {
  late Directory root;

  void write(String path, String contents) => File(p.join(root.path, path))
    ..createSync(recursive: true)
    ..writeAsStringSync(contents);

  setUpAll(() {
    root = .systemTemp.createTempSync('ciach_exported_');
    write('pubspec.yaml', '''
name: exported_pkg
environment:
  sdk: ^3.10.0
''');
    write('.dart_tool/package_config.json', '''
{
  "configVersion": 2,
  "packages": [
    { "name": "exported_pkg", "rootUri": "../", "packageUri": "lib/", "languageVersion": "3.10" }
  ]
}
''');
    write('lib/exported_pkg.dart', '''
export 'src/api.dart';

void publicTopLevel() {}
''');
    write('bin/main.dart', '''
void main() {}

void cliHelper() {}''');
    write('lib/src/api.dart', '''
import 'types.dart';

// Through each, other packages can reach the type it names: as a return
// type, a callback parameter, a type argument, a supertype, an inferred type,
// a wrapper, a type alias and a function type alias. Config and Retry are
// reached through Client's getters, Carried through Carrier's.
Client createClient() => Client();
void listen(void Function(Callback) f) {}
Future<List<Generic>> generics() async => [];
class Exported extends Base {}
final inferred = Inferred();
Carrier makeCarrier() => Carrier();
Wrapper makeWrapper() => Wrapper(1);
typedef Aliased = AliasTarget;
typedef AliasCallback = void Function(AliasArg arg);

// Through an untyped signature, other packages can reach whatever the body
// builds.
dynamic makeDynamic() => DynamicOnly();
untypedReturn() => UntypedOnly();
Function makeFunction() => () => FunctionOnly();
void callBack(cb) => cb(CallbackArg());
T makeGeneric<T>() => GenericOnly() as T;

// Let other packages reach nothing: private code, a doc link, and a typed
// function's body.
void _private() => 1.privateUsed();

extension _PrivateExtension on int {
  void privateUsed() {}
  void privateExtensionDead() {}
}

/// Mentions [DocOnly]; a doc comment doesn't let other packages reach it.
void work() {
  final body = BodyOnly()..used();
  Hidden().deep.used();
  final Shorthand s = .new();
  final Named n = .named();
}
''');
    // Every `…Dead` member is dead. Leaving out the exported API, only those of
    // types that other packages can't reach through api.dart are reported.
    write('lib/src/types.dart', '''
class Client {
  Config get config => Config();
  void clientDead() {}
  void _clientPrivateDead() {}
}

class DynamicOnly {
  void dynamicDead() {}
}

class UntypedOnly {
  void untypedDead() {}
}

class FunctionOnly {
  void functionDead() {}
}

class CallbackArg {
  void callbackArgDead() {}
}

class GenericOnly {
  void genericOnlyDead() {}
}

class Config {
  Retry get retry => Retry();
  void configDead() {}
}

class Retry {
  void retryDead() {}
}

class Callback {
  void callbackDead() {}
}

class Generic {
  void genericDead() {}
}

class Base {
  void baseDead() {}
}

class Inferred {
  void inferredDead() {}
}

class Carrier {
  Carried get carried => Carried();
}

class Carried {
  void carriedDead() {}
}

extension type Wrapper(int value) {
  void wrapperDead() {}
}

class AliasTarget {
  void aliasTargetDead() {}
}

class AliasArg {
  void aliasArgDead() {}
}

class DocOnly {
  void docOnlyDead() {}
}

class BodyOnly {
  void used() {}
  void bodyOnlyDead() {}
}

class Shorthand {
  Shorthand();
}

class Named {
  Named.named();
}

class Hidden {
  Deep get deep => Deep();
  void hiddenDead() {}
}

class Deep {
  void used() {}
  void deepDead() {}
}

void notExported() => 1.used();

extension InternalExtension on int {
  void used() {}
  void extensionDead() {}
}
''');
    write('test/helper_test.dart', '''
class Helper {
  void used() {}
  void helperDead() {}
}

void main() => Helper().used();
''');
  });

  tearDownAll(() => root.deleteSync(recursive: true));

  Future<Set<String>> dead({required bool leaveOutApi}) async {
    final result = await Ciach(
      .new(
        rootPath: root.path,
        exportedPackages: leaveOutApi ? const ['**'] : const [],
        // Lists each dead member. With transitive reporting, a type whose
        // only users are dead would be reported instead of its members.
        transitive: false,
      ),
    ).run();
    return {for (final decl in result.unused) decl.qualifiedName};
  }

  // Reported either way: private, unexported, or a member of a type that no
  // exported signature lets other packages reach. Only a doc comment mentions
  // `DocOnly`, so it is reported instead of its unused member.
  const internal = {
    'Client._clientPrivateDead',
    'DocOnly',
    'BodyOnly.bodyOnlyDead',
    'Hidden.hiddenDead',
    'Deep.deepDead',
    'Helper.helperDead',
    'InternalExtension.extensionDead',
    '_PrivateExtension.privateExtensionDead',
    'notExported',
    '_private',
    'cliHelper',
  };

  test('everything under test is dead', () async {
    expect(await dead(leaveOutApi: false), {
      ...internal,
      'publicTopLevel',
      'createClient',
      'listen',
      'generics',
      'Exported',
      'inferred',
      'makeCarrier',
      'makeWrapper',
      'Aliased',
      'AliasCallback',
      'makeDynamic',
      'untypedReturn',
      'makeFunction',
      'callBack',
      'makeGeneric',
      'DynamicOnly.dynamicDead',
      'UntypedOnly.untypedDead',
      'FunctionOnly.functionDead',
      'CallbackArg.callbackArgDead',
      'GenericOnly.genericOnlyDead',
      'work',
      'Client.config',
      'Client.clientDead',
      'Config.retry',
      'Config.configDead',
      'Retry.retryDead',
      'Callback.callbackDead',
      'Generic.genericDead',
      'Base.baseDead',
      'Inferred.inferredDead',
      'Carrier.carried',
      'Carried.carriedDead',
      'Wrapper.wrapperDead',
      'AliasTarget.aliasTargetDead',
      'AliasArg.aliasArgDead',
    });
  });

  test('what another package can reach is kept', () async {
    expect(await dead(leaveOutApi: true), internal);
  });
}
