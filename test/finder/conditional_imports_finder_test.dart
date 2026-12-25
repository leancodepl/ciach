/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/src/finder.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/example_package.dart';
import '../support/example_scans.dart';
import '../support/finder_log.dart';

void main() {
  setUpAll(resolveExample);

  group('conditional imports', () {
    Set<({String file, String name})> unusedIn(FinderResult result) => {
      for (final d in result.unused)
        if (d.filePath != 'lib/scenarios/conditional/conditional_uses.dart')
          (file: p.basename(d.filePath), name: d.qualifiedName),
    };

    test('namesakes in the variants share their references', () async {
      final result = await runFinder(
        include: const ['lib/scenarios/conditional/**'],
        exclude: const [],
      );

      check(unusedIn(result)).deepEquals({
        (file: 'platform_io.dart', name: 'conditionalDeadOnBoth'),
        (file: 'platform_web.dart', name: 'conditionalDeadOnBoth'),
        (file: 'platform_web.dart', name: 'conditionalWebOnly'),
        (file: 'platform_web.dart', name: 'ConditionalPlatform._unusedWebOnly'),
        (file: 'platform_web.dart', name: 'extension on String'),
        (file: 'unrelated.dart', name: 'conditionalIsWeb'),
        (file: 'web_label.dart', name: 'deadWebLabel'),
      });
    });

    test('a declaration whose namesake is not read is not checked', () async {
      final result = await runFinder(
        include: const [
          'lib/scenarios/conditional/platform_web.dart',
          'lib/scenarios/conditional/web_label.dart',
        ],
        exclude: const [],
      );

      check(unusedIn(result)).deepEquals({
        (file: 'platform_web.dart', name: 'ConditionalPlatform._unusedWebOnly'),
        (file: 'platform_web.dart', name: 'extension on String'),
        (file: 'web_label.dart', name: 'deadWebLabel'),
      });
    });

    test('logs each declaration that it does not check', () async {
      final lines = finderLog(.FINE);
      // A scan of its own: a result that `runFinder` cached logs nothing.
      await Ciach(
        .new(
          rootPath: examplePath,
          includeGlobs: const ['lib/scenarios/conditional/platform_web.dart'],
        ),
      ).run();

      check(lines).contains(
        'Skipped lib/scenarios/conditional/platform_web.dart:10 conditionalDeadOnBoth: '
        'its namesake in another conditional-import variant is not checked.',
      );
    });
  });
}
