/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/temp_package.dart';

void main() {
  test(
    'never reports an enum value that only `EnumName.values`, or a bare `values` in the enum, reaches',
    () async {
      await resolveExample();

      final result = await runFinder(
        include: const ['lib/scenarios/enum_values.dart'],
        exclude: const [],
      );

      check(result.unused)
        ..has(
          'enum values',
          (ds) => ds.where((d) => d.isEnumValue),
        ).qualifiedNames.isEmpty
        ..qualifiedNames.doesNotContain('IterableColor');
    },
  );

  test(
    'reports the dead members of an enum whose values only `values` reaches',
    () async {
      final root = writeTempPackage('enums', {
        'lib/enums.dart': '''
enum Qualified { a, b; static void dead() {} }

enum Bare {
  a, b;
  static bool has(String name) => values.any((value) => value.name == name);
  void dead() {}
}

enum WithConstructors {
  a.one(), b.two();
  const WithConstructors.one();
  const WithConstructors.two();
  const WithConstructors.dead();
}

// Nothing reads its values.
enum OnlyNamed { a, b; static void dead() {} }
''',
        'bin/main.dart': '''
import 'package:enums/enums.dart';

void main() {
  Bare? bare;
  OnlyNamed? onlyNamed;
  print([Qualified.values, WithConstructors.values, Bare.has('a')]);
  print([bare, onlyNamed]);
}
''',
      });

      final result = await Ciach(.new(rootPath: root.path)).run();
      check({
        for (final d in result.unused) d.qualifiedName: d.removalBlocked,
      }).deepEquals({
        'Qualified.dead': false,
        'Bare.dead': false,
        'WithConstructors.dead': false,
        'OnlyNamed': true,
      });
    },
  );
}
