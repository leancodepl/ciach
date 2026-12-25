/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';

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
        check(names)
          ..doesNotContain('IterableColor.red')
          ..doesNotContain('IterableColor.green')
          ..doesNotContain('IterableColor.blue');
        // The enum type itself is used (via `.values`) and never flagged.
        check(names).doesNotContain('IterableColor');
      },
    );

    test(
      'enum values reached via the implicit (bare) `values` getter inside the enum body are never flagged',
      () async {
        final result = await runEnumValues();
        final names = result.unused.map((d) => d.qualifiedName).toSet();
        check(names)
          ..doesNotContain('SelfIteratingUnit.first')
          ..doesNotContain('SelfIteratingUnit.second');
        // The values are genuinely absent from the report, not merely present.
        final ofEnum = result.unused
            .where((d) => d.container == 'SelfIteratingUnit' && d.isEnumValue)
            .toList();
        check(ofEnum).isEmpty;
      },
    );
  });
}
