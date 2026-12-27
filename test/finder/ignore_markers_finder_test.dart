@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/finder_log.dart';
import '../support/temp_package.dart';

void main() {
  test(
    'a marker keeps every declarator of a field or top-level variable statement',
    () async {
      final package = writeTempPackage('markers', const {
        'lib/fields.dart': '''
abstract interface class Shape {
  int get a;
  int get b;
  int get c;
}

class Square implements Shape {
  @override
  final int a = 1, b = 2, c = 3;

  // ciach:ignore
  static int x = 1, y = 2, z = 3;
}

int area(Shape shape) => shape.a + shape.b + shape.c;

// ciach:ignore
int width = 1,
    height = 2;

void main() => print(area(Square()));
''',
      });

      final result = await Ciach(.new(rootPath: package.path)).run();

      check(result.unused).isEmpty;
    },
  );

  test('--remove keeps a marked override, and its dead member', () async {
    final package = writeTempPackage('markers', const {
      'lib/hooks.dart': '''
abstract class Base {
  void hook() {}
}

class Impl extends Base {
  // ciach:ignore
  @override
  void hook() {}
}

void main() => print(Impl());
''',
    });

    final result = await Ciach(.new(rootPath: package.path)).run();

    check(result.unused).single
      ..has('qualifiedName', (d) => d.qualifiedName).equals('Base.hook')
      ..removalBlocked.isTrue;
  });

  // Nothing calls these declarations, and markers keep some of them: on the
  // line before, trailing, in a range, and for a whole file.
  const marked = {
    'lib/single.dart': '''
// ciach:ignore
void keptNextLine() {}

/// Documented.
// ciach:ignore
@Deprecated('Use something else.')
void keptAmongMetadata() {}

void keptTrailing() {} // ciach:ignore

void reported() {}

// ciach:ignore

void reportedAfterBlankLine() {}

class Catalog {
  // ciach:ignore
  void keptMember() {}

  void reportedMember() {}
}

const marker = '// ciach:ignore'; void reportedBesideString() {}

// ciach:ignroe
void reportedAfterTypo() {}
''',
    'lib/range.dart': '''
void reportedBefore() {}

// ciach:ignore-start
void keptInRange() {}

class KeptInRange {
  void keptMember() {}
}
// ciach:ignore-end

void reportedAfter() {}
''',
    'lib/ignored.dart': '''
// ciach:ignore-file
import 'helper.dart';

void keptInIgnoredFile() => helper();
''',
    'lib/helper.dart': '''
/// Used only from the ignored file, which still counts.
void helper() {}
''',
  };

  test('marked declarations are not reported, and the log says why', () async {
    final package = writeTempPackage('markers', marked);
    final lines = finderLog(.FINE);

    final result = await Ciach(.new(rootPath: package.path)).run();

    check({
      for (final d in result.unused) (d.filePath, d.qualifiedName),
    }).deepEquals({
      ('lib/single.dart', 'reported'),
      ('lib/single.dart', 'reportedAfterBlankLine'),
      ('lib/single.dart', 'Catalog.reportedMember'),
      ('lib/single.dart', 'marker'),
      ('lib/single.dart', 'reportedBesideString'),
      ('lib/single.dart', 'reportedAfterTypo'),
      ('lib/range.dart', 'reportedBefore'),
      ('lib/range.dart', 'reportedAfter'),
    });
    check(lines.where((l) => l.startsWith('Skipped '))).deepEquals([
      'Skipped lib/ignored.dart: marked `// ciach:ignore-file`.',
      'Skipped lib/range.dart:4 keptInRange: kept by `// ciach:ignore-start` on line 3.',
      'Skipped lib/range.dart:6 KeptInRange: kept by `// ciach:ignore-start` on line 3.',
      'Skipped lib/range.dart:7 KeptInRange.keptMember: kept by `// ciach:ignore-start` on line 3.',
      'Skipped lib/single.dart:2 keptNextLine: kept by `// ciach:ignore` on line 1.',
      'Skipped lib/single.dart:7 keptAmongMetadata: kept by `// ciach:ignore` on line 5.',
      'Skipped lib/single.dart:9 keptTrailing: kept by `// ciach:ignore` on line 9.',
      'Skipped lib/single.dart:17 Catalog: declares Catalog.keptMember, kept by `// ciach:ignore`.',
      'Skipped lib/single.dart:19 Catalog.keptMember: kept by `// ciach:ignore` on line 18.',
    ]);
  });

  test('warns about a marker that keeps nothing and an unknown one', () async {
    final package = writeTempPackage('markers', marked);
    final warnings = finderLog(.WARNING);

    await Ciach(.new(rootPath: package.path)).run();

    check(warnings).deepEquals([
      'lib/single.dart:13: `// ciach:ignore` keeps no declaration: on a line of its own it applies to the declaration on the next line, after code to the one named on its line.',
      'lib/single.dart:26: unknown marker `ciach:ignroe`; the markers are ciach:ignore, ciach:ignore-file, ciach:ignore-start and ciach:ignore-end.',
    ]);
  });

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
  });
}
