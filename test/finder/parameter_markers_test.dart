/*
 * AI-Provenance:
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/util/log.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/temp_package.dart';

void main() {
  /// Scans a package made of [library] and [main], and returns the names in
  /// the report and the lines of the markers that ciach warns about.
  Future<({Set<String> unused, List<String> warnings})> scan(
    String library,
    String main,
  ) async {
    final root = writeTempPackage('markers', {
      'lib/markers.dart': library,
      'bin/main.dart': '''
import 'package:markers/markers.dart';

$main''',
    });
    final warnings = <String>[];
    final subscription = Logger.root.onRecord
        .where((r) => r.level >= .WARNING)
        .listen((r) => warnings.add(r.message.split(': ').first));
    addTearDown(subscription.cancel);
    final result = await Ciach(.new(rootPath: root.path)).run();
    check(
      File(p.join(root.path, 'lib/markers.dart')).readAsStringSync(),
    ).equals(library);
    return (
      unused: result.unused.map((d) => d.qualifiedName).toSet(),
      warnings: warnings,
    );
  }

  test('a marker keeps the parameter that it stands above or after', () async {
    final result = await scan(
      '''
int above(
  int a,
  // ciach:ignore
  int kept,
  int reported,
) => a;

int after(
  int a,
  int kept, // ciach:ignore
  int reported,
) => a;

int sameLine(
  int a, int kept, int alsoKept, // ciach:ignore
) => a;

int range(
  int a,
  // ciach:ignore-start
  int kept,
  int alsoKept,
  // ciach:ignore-end
  int reported,
) => a;

int generic<T extends List<int>>(
  int a, {
  // ciach:ignore
  T? kept,
  T? reported,
}) => a;

class Box {
  Box(
    this.a,
    // ciach:ignore
    int kept,
    int reported,
  );

  final int a;
}
''',
      '''
void main() {
  print([above(1, 2, 3), after(1, 2, 3), sameLine(1, 2, 3)]);
  print([range(1, 2, 3, 4), generic(1, kept: [1], reported: [1])]);
  print(Box(1, 2, 3).a);
}
''',
    );

    check(result)
      ..has('unused', (r) => r.unused).deepEquals({
        'above.reported',
        'after.reported',
        'range.reported',
        'generic.reported',
        'Box.new.reported',
      })
      ..has('warnings', (r) => r.warnings).isEmpty;
  });

  test('a marker keeps a parameter written on several lines', () async {
    final result = await scan(
      '''
class Label {
  const Label(this.text);
  final String text;
}

int several(
  int a, {
  // ciach:ignore
  void Function(
    int x,
  )? kept,
  // ciach:ignore
  @Label('a, (b')
  int? annotated,
  // ciach:ignore
  /// Documented.
  int? documented,
  int? reported,
}) => a;
''',
      '''
void main() {
  print(const Label('a').text);
  print(several(1, kept: null, annotated: 1, documented: 1, reported: 1));
}
''',
    );

    check(result)
      ..has('unused', (r) => r.unused).deepEquals({'several.reported'})
      ..has('warnings', (r) => r.warnings).isEmpty;
  });

  test('a marker keeps an optional parameter that no call passes', () async {
    final result = await scan('''
int scale(
  int a, {
  // ciach:ignore
  int kept = 1,
  int reported = 1,
}) => a * kept * reported;
''', 'void main() => print(scale(1));\n');

    check(result)
      ..has('unused', (r) => r.unused).deepEquals({'scale.reported'})
      ..has('warnings', (r) => r.warnings).isEmpty;
  });

  test('a marker keeps an optional `this.x` that no call passes', () async {
    final result = await scan(
      '''
class Point {
  Point({
    this.x = 0,
    // ciach:ignore
    this.y = 0,
    this.z = 0,
  });

  final int x;
  final int y;
  final int z;
}
''',
      '''
void main() {
  final point = Point(x: 1);
  print([point.x, point.y, point.z]);
}
''',
    );

    check(result)
      ..has('unused', (r) => r.unused).deepEquals({'Point.new.z'})
      ..has('warnings', (r) => r.warnings).isEmpty;
  });

  test('a marker keeps a parameter after a default value with `<`', () async {
    final result = await scan(
      '''
int flags(
  int a, {
  int shifted = 1 << 3,
  bool less = 1 < 2,
  Map<int, int> map = const <int, int>{},
  // ciach:ignore
  int? kept,
  int? reported,
}) => less ? a + shifted : map.length;
''',
      '''
void main() => print(
  flags(1, shifted: 1, less: true, map: {}, kept: 1, reported: 1),
);
''',
    );

    check(result)
      ..has('unused', (r) => r.unused).deepEquals({'flags.reported'})
      ..has('warnings', (r) => r.warnings).isEmpty;
  });

  test('a marker that keeps no parameter gives a warning', () async {
    final result = await scan('''
class Point {
  Point(
    this.x,
    // ciach:ignore
    this.y,
  );

  final int x;
  final int y;
}

List<int> doubled(List<int> values) => values
    // ciach:ignore
    .map((value) => value * 2)
    .toList();
''', 'void main() => print([Point(1, 2).x, doubled([1])]);\n');

    check(result)
      ..has('unused', (r) => r.unused).deepEquals({'Point.y'})
      ..has(
        'warnings',
        (r) => r.warnings,
      ).deepEquals(['lib/markers.dart:4', 'lib/markers.dart:13']);
  });
}
