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
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/package_config.dart';
import '../support/temp_package.dart';

void main() {
  final fixturePath = p.join(Directory.current.path, 'example');

  Future<Set<String>> findUnused(
    List<String> include, {
    bool skipOverrides = true,
  }) async {
    final result = await Ciach(
      .new(
        rootPath: fixturePath,
        includeGlobs: include,
        skipOverrides: skipOverrides,
      ),
    ).run();
    return result.unused.map((d) => d.qualifiedName).toSet();
  }

  const expected = {
    'NeverCalled.call',
    'OnlyCalledFromDeadCode.call',
    'callFromDeadCode',
    'UnusedStaticCall.call',
    'NeverCalledBase.call',
  };

  test(
    'reports only the `call` methods that no object invocation, tear-off or explicit `.call` uses',
    () async {
      check(
        await findUnused(const [
          'lib/scenarios/call_methods.dart',
          'lib/scenarios/call_methods_uses.dart',
        ]),
      ).deepEquals(expected);
    },
  );

  test(
    'counts a use of a `call` method for its overrides when they are checked',
    () async {
      check(
        await findUnused(const [
          'lib/scenarios/call_methods.dart',
          'lib/scenarios/call_methods_uses.dart',
        ], skipOverrides: false),
      ).deepEquals({...expected, 'NeverCalledOverride.call'});
    },
  );

  test(
    'counts the implicit uses of a `call` method in a file that is not scanned',
    () async {
      check(
        await findUnused(const ['lib/scenarios/call_methods.dart']),
      ).deepEquals(expected);
    },
  );

  test(
    'finds an implicit use that comes before the `call` declaration on its line',
    () async {
      final root = writeTempPackage('line', {
        // Wrapping the use as `(A()).call` moves the `call` name after it.
        'lib/line.dart': '''
class A { int get one => A()(1); int call(int x) => x; }
''',
        'bin/main.dart': '''
import 'package:line/line.dart';

void main() => print(A().one);
''',
      });

      final result = await Ciach(.new(rootPath: root.path)).run();

      check(result.unused.map((d) => d.qualifiedName)).isEmpty;
    },
  );

  test(
    'keeps a `call` method that is used only through an override in a file that is not scanned',
    () async {
      final root = writeTempPackage('unscanned', {
        'lib/base.dart': '''
abstract class Base {
  int call(int x);
}
''',
        'lib/override.dart': '''
import 'package:unscanned/base.dart';

class Override extends Base {
  @override
  int call(int x) => x;
}
''',
        'bin/main.dart': '''
import 'package:unscanned/override.dart';

void main() => print(Override()(1));
''',
      });

      final result = await Ciach(
        .new(rootPath: root.path, includeGlobs: const ['lib/base.dart']),
      ).run();

      check(result.unused.map((d) => d.qualifiedName)).isEmpty;
    },
  );

  test(
    'keeps a `call` method that overrides one outside the analysis root',
    () async {
      final parent = writeTempPackage('parent', {
        'lib/base.dart': '''
abstract class Base {
  int call(int x);
}
''',
      });
      final root = writeTempPackage('outside', {
        '.dart_tool/package_config.json': packageConfig({
          'outside': '.',
          'parent': parent.path,
        }),
        'bin/main.dart': '''
import 'package:parent/base.dart';

class Override extends Base {
  int call(int x) => x;
}

class NeverCalled {
  int call(int x) => x;
}

void main() => print([Override(), NeverCalled()]);
''',
      });

      final result = await Ciach(.new(rootPath: root.path)).run();

      check(
        result.unused.map((d) => d.qualifiedName),
      ).deepEquals(['NeverCalled.call']);
    },
  );

  test(
    'reports an unused `call` method next to a private one with several explicit uses',
    () async {
      final root = writeTempPackage('explicit', {
        'bin/main.dart': '''
class _Explicit {
  int call(int x) => x;
}

class NeverCalled {
  int call() => 1;
}

void main() {
  print(_Explicit().call(1));
  print(_Explicit().call(2));
  print(NeverCalled());
}
''',
      });

      final result = await Ciach(.new(rootPath: root.path)).run();

      check(
        result.unused.map((d) => d.qualifiedName),
      ).deepEquals(['NeverCalled.call']);
    },
  );

  test(
    'keeps the `call` methods that a mixin application class inherits together',
    () async {
      final root = writeTempPackage('mixins', {
        'bin/main.dart': '''
abstract class Interface {
  int call(int x);
}

mixin Mixin {
  int call(int x) => x;
}

class Base {}

class Application = Base with Mixin implements Interface;

void main() {
  print(Application()(1));
  final Interface interface = Application();
  print(interface);
}
''',
      });

      final result = await Ciach(.new(rootPath: root.path)).run();

      check(result.unused.map((d) => d.qualifiedName)).isEmpty;
    },
  );

  test(
    'keeps every `call` method when an error may be a use of any of them',
    () async {
      final root = writeTempPackage('unknown', {
        // The server finds no method at `:final call`.
        'bin/main.dart': '''
class Matched {
  int call() => 1;
}

class NeverCalled {
  int call() => 1;
}

void main() {
  if (Matched() case Matched(:final call)) {
    print(call());
  }
  print(NeverCalled());
}
''',
      });

      final result = await Ciach(.new(rootPath: root.path)).run();

      check(result.unused.map((d) => d.qualifiedName)).isEmpty;
    },
  );
}
