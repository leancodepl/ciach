/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:test/scaffolding.dart';

import '../support/finder_log.dart';
import '../support/temp_package.dart';

void main() {
  group('a marker that is not needed', () {
    /// The warnings of a scan of a package with [source] in `lib/a.dart`,
    /// and [otherFiles].
    Future<List<String>> warningsFor(
      String source, {
      bool includePublic = true,
      bool transitive = true,
      Set<SymbolKind> kinds = FinderOptions.defaultKinds,
      Map<String, String> otherFiles = const {},
    }) async {
      final package = writeTempPackage('markers', {
        'lib/a.dart': source,
        ...otherFiles,
      });
      final warnings = finderLog(.WARNING);
      await Ciach(
        .new(
          rootPath: package.path,
          includePublic: includePublic,
          transitive: transitive,
          kinds: kinds,
        ),
      ).run();
      return warnings;
    }

    String unneeded(int line, [String marker = 'ciach:ignore']) =>
        'lib/a.dart:$line: `// $marker` is not needed: ciach reports nothing without it.';

    test('gets a warning at used code, but not at unused code', () async {
      final warnings = await warningsFor('''
// ciach:ignore
int used() => 1;

// ciach:ignore
int unused() => 1;

int trailing() => 1; // ciach:ignore

// ciach:ignore-start
class A {
  int member() => 1;
}
// ciach:ignore-end

// ciach:ignore-start
int alsoUsed() => 1;
int alsoUnused() => 1;
// ciach:ignore-end

void main() => print(used() + trailing() + A().member() + alsoUsed());
''');

      check(warnings).deepEquals([
        unneeded(1),
        unneeded(7),
        unneeded(9, 'ciach:ignore-start'),
      ]);
    });

    test(
      'gets no warning when only marked code uses the declaration',
      () async {
        final warnings = await warningsFor('''
// ciach:ignore
int ping(int n) => pong(n);
// ciach:ignore
int pong(int n) => ping(n);

// ciach:ignore
int root(int n) => viaUnmarked(n);
int viaUnmarked(int n) => n > 0 ? root(n - 1) : 0;


void main() {}
''');

        check(warnings).isEmpty;
      },
    );

    test('gets no warning at a function with an unused parameter', () async {
      final warnings = await warningsFor('''
// ciach:ignore
int unread(int a, int b) => a;

int marked(
  int a,
  // ciach:ignore
  int unreadHere, {
  // ciach:ignore
  int unsupplied = 1,
  // ciach:ignore
  int supplied = 1,
}) => a + unsupplied + supplied;

void main() => print(unread(1, 2) + marked(1, 2, supplied: 3));
''');

      check(warnings).deepEquals([unneeded(10)]);
    });

    test(
      'gets no warning in an unused type, or at a field that is never read',
      () async {
        final warnings = await warningsFor('''
class Unused {
  // ciach:ignore
  int member() => 1;
  int caller() => member();
}

class Person {
  // ciach:ignore
  int age = 0;
}


void main() {
  Person().age = 1;
}
''');

        check(warnings).isEmpty;
      },
    );

    test(
      'gets no warning at code that only tests or doc comments use',
      () async {
        final warnings = await warningsFor(
          '''
// ciach:ignore
int testOnly() => 1;

// ciach:ignore
int docOnly() => 1;

/// See [docOnly].

void main() {}
''',
          otherFiles: {
            'test/a_test.dart': '''
import 'package:markers/a.dart';

void main() => print(testOnly());
''',
          },
        );

        check(warnings).isEmpty;
      },
    );

    test(
      'gets no warning at a declaration that the options leave out',
      () async {
        final warnings = await warningsFor('''
// ciach:ignore
int used() => 1;

void main() => print(used());
''', includePublic: false);

        check(warnings).isEmpty;
      },
    );

    test(
      'gets no warning at a local function of a kind that is left out',
      () async {
        final warnings = await warningsFor(
          '''
void main() => A().method();

class A {
  void method() {
    // ciach:ignore
    int local(int a, int b) => a;
    print(local(1, 2));
  }
}
''',
          kinds: {.class$, .method, parameterKind},
        );

        check(warnings).isEmpty;
      },
    );

    test(
      'without `transitive` gets no warning at code that only unused code uses',
      () async {
        final warnings = await warningsFor('''
// ciach:ignore
int chained() => 1;
int unused() => chained();


void main() {}
''', transitive: false);

        check(warnings).isEmpty;
      },
    );

    test('gets no warning at an unused `toJson` hook', () async {
      final warnings = await warningsFor('''
class A {
  // ciach:ignore
  Map<String, Object?> toJson() => {};
}

void main() => print(A());
''');

      check(warnings).isEmpty;
    });

    test('gets a warning at a helper for tests that a test uses', () async {
      final warnings = await warningsFor(
        'void main() {}',
        otherFiles: {
          'test/a_test.dart': '''
// ciach:ignore
int helper() => 1;

void main() => print(helper());
''',
        },
      );

      check(warnings).deepEquals([
        'test/a_test.dart:1: `// ciach:ignore` is not needed: ciach reports nothing without it.',
      ]);
    });

    test('gets a warning at an enum value that `values` uses', () async {
      final warnings = await warningsFor('''
enum E {
  // ciach:ignore
  a,
  b,
}

enum F {
  // ciach:ignore
  a,
  b,
}

void main() => print([E.values, F.b]);
''');

      check(warnings).deepEquals([unneeded(2)]);
    });

    test('at an operator gets a warning only when the code uses it', () async {
      final warnings = await warningsFor('''
class A {
  // ciach:ignore
  A operator +(A other) => other;
  // ciach:ignore
  A operator -(A other) => other;
  A operator *(A other) => other;
}

void main() => print(A() + A() * A());
''');

      check(warnings).deepEquals([unneeded(2)]);
    });

    test(
      'at a `call` method gets a warning only when the code uses it',
      () async {
        final warnings = await warningsFor('''
class A {
  // ciach:ignore
  int call() => 1;
}

class B {
  // ciach:ignore
  int call() => 1;
}

class C {
  int call() => 1;
}

void main() => print([A()(), B(), C()()]);
''');

        check(warnings).deepEquals([unneeded(2)]);
      },
    );

    test('at a file gets a warning only when nothing in it is reported', () async {
      final warnings = await warningsFor(
        '''
import 'b.dart';
import 'c.dart';
import 'd.dart';
import 'e.dart';
import 'f.dart';
import 'g.dart';
import 'h.dart';
import 'derived.dart';

void main() => print([used(), partlyUsed(), B() + B(), f(1, 2), G().value, 1.twice, Derived()]);
''',
        otherFiles: {
          'lib/b.dart': '''
int used() => 1;

// ciach:ignore-file
class B {
  B operator +(B other) => other;
  @override
  String toString() => 'B';
}
''',
          'lib/c.dart': '''
// ciach:ignore-file
int partlyUsed() => 1;
int unused() => 1;
''',
          // Only the other file uses each of these two.
          'lib/d.dart': '''
// ciach:ignore-file
import 'e.dart';

int ping(int n) => pong(n);
''',
          'lib/e.dart': '''
// ciach:ignore-file
import 'd.dart';

int pong(int n) => ping(n);
''',
          'lib/f.dart': '''
// ciach:ignore-file
int f(int a, int unread) => a;
''',
          'lib/g.dart': '''
// ciach:ignore-file
class G {
  int value = 0;
  G operator -(G other) => other;
}
''',
          'lib/h.dart': '''
// ciach:ignore-file
extension Doubling on int {
  int get twice => this * 2;
}
''',
          'lib/entry_point.dart': '''
// ciach:ignore-file

void main() {}
''',
          // `--remove` would delete the override along with `Base.unused`.
          'lib/base.dart': '''
abstract class Base {
  void unused();
}
''',
          'lib/derived.dart': '''
// ciach:ignore-file
import 'base.dart';

class Derived extends Base {
  @override
  void unused() {}
}
''',
        },
      );

      check(warnings).deepEquals([
        'lib/b.dart:3: `// ciach:ignore-file` is not needed: ciach reports nothing without it.',
        'lib/h.dart:1: `// ciach:ignore-file` is not needed: ciach reports nothing without it.',
      ]);
    });

    test(
      'at a file gets no warning when the options leave declarations out',
      () async {
        Future<List<String>> warnings({
          bool includePublic = true,
          Set<SymbolKind> kinds = FinderOptions.defaultKinds,
        }) => warningsFor(
          '''
import 'b.dart';

void main() => print(used());
''',
          includePublic: includePublic,
          kinds: kinds,
          otherFiles: {
            'lib/b.dart': '''
// ciach:ignore-file
int used() => _used();
int _used() => 1;
''',
          },
        );

        check(await warnings()).length.equals(1);
        check(await warnings(includePublic: false)).isEmpty;
        check(await warnings(kinds: {.function})).isEmpty;
      },
    );

    test(
      'scans only once when each marker keeps code that is surely unused',
      () async {
        final package = writeTempPackage('markers', const {
          'lib/a.dart': '''
// ciach:ignore
int unused() => 1;

// ciach:ignore
int testOnly() => 1;

// ciach:ignore
int recursive(int n) => recursive(n);

// ciach:ignore
int docOnly() => 1;

/// See [docOnly].
void main() {}
''',
          'test/a_test.dart': '''
import 'package:markers/a.dart';

void main() => print(testOnly());
''',
          'lib/b.dart': '''
// ciach:ignore-file
int alsoUnused() => 1;
''',
        });
        final lines = finderLog(.INFO);

        await Ciach(.new(rootPath: package.path)).run();

        check(lines.where((l) => l.startsWith('Collecting '))).length.equals(1);
      },
    );
  });
}
