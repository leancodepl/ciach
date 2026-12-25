/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/finder.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

void main() {
  test(
    "`@pragma('vm:entry-point')` keeps the declaration and the class that declares it, and no other annotation or `pragma` class does",
    () async {
      final result = await Ciach(
        .new(
          rootPath: p.join(Directory.current.path, 'example'),
          includeGlobs: const ['lib/scenarios/vm_entry_points*.dart'],
        ),
      ).run();

      check(result.unused.map((d) => d.qualifiedName)).unorderedEquals({
        'Host.helper',
        'inlined',
        'deprecatedMention',
        'localPragma',
        // Its only user is `localPragma`.
        'pragma',
      });
    },
  );
}
