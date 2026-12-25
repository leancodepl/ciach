/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_package.dart';
import '../support/example_scans.dart';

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
}
