/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/src/finder.dart';
import 'package:test/scaffolding.dart';

import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/package_config.dart';
import '../support/temp_package.dart';

void main() {
  setUpAll(resolveExample);

  const expected = {
    'NeverCalled.call',
    'OnlyCalledFromDeadCode.call',
    'callFromDeadCode',
    'UnusedStaticCall.call',
    'NeverCalledBase.call',
  };

  Future<Set<String>> scanFixture({
    bool withUses = true,
    bool skipOverrides = true,
  }) async {
    final result = await runFinder(
      include: [
        'lib/scenarios/call_methods.dart',
        if (withUses) 'lib/scenarios/call_methods_uses.dart',
      ],
      exclude: const [],
      skipOverrides: skipOverrides,
      transitive: true,
    );
    return result.unused.map((d) => d.qualifiedName).toSet();
  }

  test(
    'reports only the `call` methods that no object invocation, tear-off or explicit `.call` uses',
    () async {
      check(await scanFixture()).deepEquals(expected);
    },
  );

  test(
    'counts a use of a `call` method for its overrides when they are checked',
    () async {
      check(
        await scanFixture(skipOverrides: false),
      ).deepEquals({...expected, 'NeverCalledOverride.call'});
    },
  );

  test(
    'counts the implicit uses of a `call` method in a file that is not scanned',
    () async {
      check(await scanFixture(withUses: false)).deepEquals(expected);
    },
  );

  /// Returns the names that a scan reports in a package named `ops` with
  /// [files], by their paths in the package.
  Future<List<String>> scanFiles(
    Map<String, String> files, {
    List<String> include = const [],
  }) async {
    final root = writeTempPackage('ops', files).path;
    final result = await Ciach(
      .new(rootPath: root, includeGlobs: include),
    ).run();
    return [for (final d in result.unused) d.qualifiedName];
  }

  test(
    'finds an implicit use that comes before the `call` declaration on its line',
    () async {
      final unused = await scanFiles({
        // Wrapping the use as `(A()).call` moves the `call` name after it.
        'lib/line.dart': '''
class A { int get one => A()(1); int call(int x) => x; }
''',
        'bin/main.dart': '''
import 'package:ops/line.dart';

void main() => print(A().one);
''',
      });

      check(unused).isEmpty;
    },
  );

  test(
    'keeps a `call` method that is used only through an override in a file that is not scanned',
    () async {
      final unused = await scanFiles(
        {
          'lib/base.dart': '''
abstract class Base {
  int call(int x);
}
''',
          'lib/override.dart': '''
import 'package:ops/base.dart';

class Override extends Base {
  @override
  int call(int x) => x;
}
''',
          'bin/main.dart': '''
import 'package:ops/override.dart';

void main() => print(Override()(1));
''',
        },
        include: const ['lib/base.dart'],
      );

      check(unused).isEmpty;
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
      final unused = await scanFiles({
        '.dart_tool/package_config.json': packageConfig({
          'ops': '.',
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

      check(unused).deepEquals(['NeverCalled.call']);
    },
  );

  test(
    'reports an unused `call` method next to a private one with several explicit uses',
    () async {
      final unused = await scanFiles({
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

      check(unused).deepEquals(['NeverCalled.call']);
    },
  );

  test(
    'keeps the `call` methods that a mixin application class inherits together',
    () async {
      final unused = await scanFiles({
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

      check(unused).isEmpty;
    },
  );

  test(
    'keeps every `call` method when an error may be a use of any of them',
    () async {
      final unused = await scanFiles({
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

      check(unused).isEmpty;
    },
  );
}
