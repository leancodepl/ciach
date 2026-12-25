/*
 * AI-Provenance:
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:test/test.dart';

import '../support/example_package.dart';
import '../support/example_scans.dart';

void main() {
  test(
    'keeps the unread fields of a used FFI struct or union, and reports an unused struct as a whole',
    () async {
      await resolveExample();

      final result = await runFinder(
        include: const ['lib/scenarios/ffi_struct_fields.dart'],
        exclude: const [],
        transitive: true,
      );

      expect(result.unused.map((d) => d.qualifiedName), {
        'Pixel.channels',
        'Pixel.isBlack',
        'Pixel.reset',
        'Unused',
        'UnusedInner',
        'UnusedOuter',
        'UnusedNode',
        'Lookalike.unread',
      });
    },
  );
}
