/*
 * AI-Provenance:
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:ciach/src/finder.dart';
import 'package:test/test.dart';

import '../support/example_package.dart';

void main() {
  test(
    'keeps the unread fields of a used FFI struct or union, and reports an unused struct as a whole',
    () async {
      await resolveExample();

      final result = await Ciach(
        .new(
          rootPath: examplePath,
          includeGlobs: const ['lib/scenarios/ffi_struct_fields.dart'],
        ),
      ).run();

      expect(result.unused.map((d) => d.qualifiedName), {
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
