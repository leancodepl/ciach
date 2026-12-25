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
    Set<String> unusedIn(FinderResult result) => {
      for (final d in result.unused)
        if (d.filePath != 'lib/scenarios/conditional/conditional_uses.dart')
          '${p.basename(d.filePath)}:${d.qualifiedName}',
    };

    test('namesakes in the variants share their references', () async {
      final result = await runFinder(
        include: const ['lib/scenarios/conditional/**'],
        exclude: const [],
      );

      check(unusedIn(result)).deepEquals({
        'platform_io.dart:conditionalDeadOnBoth',
        'platform_web.dart:conditionalDeadOnBoth',
        'platform_web.dart:conditionalWebOnly',
        'platform_web.dart:ConditionalPlatform._unusedWebOnly',
        'platform_web.dart:extension on String',
        'unrelated.dart:conditionalIsWeb',
        'web_label.dart:deadWebLabel',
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
        'platform_web.dart:ConditionalPlatform._unusedWebOnly',
        'platform_web.dart:extension on String',
        'web_label.dart:deadWebLabel',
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
