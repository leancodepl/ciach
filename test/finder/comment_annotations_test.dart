/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:test/scaffolding.dart';

import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  test(
    'a comment that mentions `@override` or `vm:entry-point` does not keep a declaration, unlike a real `@pragma`',
    () async {
      await resolveExample();

      check(
        await findUnused(
          include: const ['lib/scenarios/comment_annotations.dart'],
          exclude: const [],
        ),
      ).deepEquals({
        'deadAfterHeaderBlock',
        'deadOverrideInDoc',
        'deadEntryPointInDoc',
        'deadOverrideTrailing',
        'deadEntryPointTrailing',
        'deadOverrideBlankSeparated',
        'deadEntryPointBlankSeparated',
        'deadOverrideBareBlock',
        'deadEntryPointBareBlock',
      });
    },
  );
}
