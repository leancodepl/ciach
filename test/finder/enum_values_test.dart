/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:ciach/ciach.dart';
import 'package:test/test.dart';

import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/temp_package.dart';

void main() {
  setUpAll(resolveExample);

  group('enum `.values` detection fix', () {
    // Scan only the enum-`.values` fixture (enums kept alive by in-file refs).
    Future<FinderResult> runEnumValues() => runFinder(
      include: ['lib/scenarios/enum_values.dart'],
      exclude: const [],
    );

    test(
      'enum values reached only via qualified `EnumName.values` iteration are never flagged',
      () async {
        final names = (await runEnumValues()).unused
            .map((d) => d.qualifiedName)
            .toSet();
        // All three values are reachable through `IterableColor.values`.
        expect(names, isNot(contains('IterableColor.red')));
        expect(names, isNot(contains('IterableColor.green')));
        expect(names, isNot(contains('IterableColor.blue')));
        // The enum type itself is used (via `.values`) and never flagged.
        expect(names, isNot(contains('IterableColor')));
      },
    );

    test(
      'enum values reached via the implicit (bare) `values` getter inside the enum body are never flagged',
      () async {
        final result = await runEnumValues();
        final names = result.unused.map((d) => d.qualifiedName).toSet();
        expect(names, isNot(contains('SelfIteratingUnit.first')));
        expect(names, isNot(contains('SelfIteratingUnit.second')));
        // The values are genuinely absent from the report, not merely present.
        final ofEnum = result.unused
            .where((d) => d.container == 'SelfIteratingUnit' && d.isEnumValue)
            .toList();
        expect(ofEnum, isEmpty);
      },
    );
  });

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
      expect(
        {for (final d in result.unused) d.qualifiedName: d.removalBlocked},
        {
          'Qualified.dead': false,
          'Bare.dead': false,
          'WithConstructors.dead': false,
          'OnlyNamed': true,
        },
      );
    },
  );
}
