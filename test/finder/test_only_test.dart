/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/example_scans.dart';
import '../support/temp_package.dart';

void main() {
  const localAnnotationFile = 'lib/scenarios/test_only_local_annotation.dart';
  DeadReferrer referrer(
    String qualifiedName,
    int line, [
    String filePath = 'lib/scenarios/test_only.dart',
  ]) => (qualifiedName: qualifiedName, filePath: filePath, line: line);

  for (final transitive in [true, false]) {
    test(
      'lists the declarations that only tests use apart from the unused ones and leaves out the ones marked `@visibleForTesting` (transitive: $transitive)',
      () async {
        final result = await runFinder(
          include: const ['lib/scenarios/test_only*.dart'],
          exclude: const [],
          transitive: transitive,
        );

        check(result)
          ..unused.qualifiedNames.deepEquals(['deadCaller', 'markedButUnused'])
          ..has(
            'testOnly with referrers',
            (f) => f.testOnly.map(
              (d) => [d.qualifiedName, ...d.onlyReferencedFrom],
            ),
          ).deepEquals([
            ['calledOnlyFromTests'],
            ['calledFromIntegrationTest'],
            ['calledFromPatrolTest'],
            ['mentionedInDocsAndTests'],
            // Only dead code calls it outside the tests.
            if (transitive) ['calledFromTestsAndDeadCode'],
            // Reported once, without its member.
            ['OnlyTestsConstruct'],
            ['Mixed.onlyTestsCall'],
            ['Channel.tests'],
            ['ConstructedInTests.named'],
            ['TestOnlyGetter.doubledInTests'],
            ['startsChain'],
            if (transitive) ...[
              ['_continuesChain', referrer('startsChain', 88)],
              ['endsChain', referrer('_continuesChain', 93)],
              ['cycleStart'],
              ['cycleEnd', referrer('cycleStart', 107)],
              [
                '_Local',
                referrer('visibleForTesting', 20, localAnnotationFile),
              ],
              [
                'visibleForTesting',
                referrer('markedByLocalAnnotation', 23, localAnnotationFile),
              ],
            ],
            // Its `visibleForTesting` is not the one from `package:meta`.
            ['markedByLocalAnnotation'],
          ]);
      },
    );
  }

  test(
    'a member that a test uses where its type is named, and the app uses where it is not, is not reported as used only in tests',
    () async {
      final root = writeTempPackage('demo', {
        'lib/demo.dart': '''
import 'src/helper.dart';

Object make() => Helper();
''',
        'lib/src/helper.dart': '''
class Helper {
  void run() {}

  void close() {}
}
''',
        'bin/make.dart': '''
import 'package:demo/src/helper.dart';

Helper make() => Helper();
''',
        'bin/main.dart': '''
import 'make.dart';

void main() => make().close();
''',
        'test/helper_test.dart': '''
import 'package:demo/src/helper.dart';

void main() => Helper()
  ..run()
  ..close();
''',
      });

      final result = await Ciach(
        .new(rootPath: root.path, exportedPackages: const ['**']),
      ).run();

      check(result.testOnly).qualifiedNames.deepEquals(['Helper.run']);
    },
  );
}
