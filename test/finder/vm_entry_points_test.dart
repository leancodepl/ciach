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
import '../support/example_scans.dart';

void main() {
  test(
    "`@pragma('vm:entry-point')` keeps the declaration and the class that declares it, and no other annotation or `pragma` class does",
    () async {
      final result = await runFinder(
        include: const ['lib/scenarios/vm_entry_points*.dart'],
        exclude: const [],
        transitive: true,
      );

      check(result.unused).qualifiedNames.unorderedEquals([
        'Host.helper',
        'inlined',
        'deprecatedMention',
        'localPragma',
        // Its only user is `localPragma`.
        'pragma',
      ]);
    },
  );
}
