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

  test(
    'a marker or annotation at a declaring parameter applies only to that one',
    () async {
      final package = writeTempPackage('markers', const {
        'lib/shapes.dart': '''
abstract interface class Shape {
  int get a;
}

class const Square({
  @override final int a = 1,
  final int afterOverride = 2,
}) implements Shape;

class const Circle({
  // ciach:ignore
  final int kept = 1,
  final int afterMarker = 2,
});

// ciach:ignore
class const Line({
  final int first = 1,
});

void main() => print([const Square().a, const Circle(), const Line()]);
''',
      });

      final result = await Ciach(.new(rootPath: package.path)).run();

      check([
        for (final finding in result.unused)
          if (finding.kind == .field) finding.qualifiedName,
      ]).deepEquals([
        'Square.afterOverride',
        'Circle.afterMarker',
        'Line.first',
      ]);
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
}
