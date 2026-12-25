/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/temp_package.dart';

void main() {
  const fixture = ['lib/scenarios/test_only*.dart'];
  const localAnnotationFile = 'lib/scenarios/test_only_local_annotation.dart';
  DeadReferrer referrer(
    String qualifiedName,
    int line, [
    String filePath = 'lib/scenarios/test_only.dart',
  ]) => (qualifiedName: qualifiedName, filePath: filePath, line: line);
  final examplePath = p.join(Directory.current.path, 'example');

  for (final transitive in [true, false]) {
    test(
      'lists the declarations that only tests use apart from the unused ones and leaves out the ones marked `@visibleForTesting` (transitive: $transitive)',
      () async {
        final result = await Ciach(
          .new(
            rootPath: examplePath,
            includeGlobs: fixture,
            transitive: transitive,
          ),
        ).run();

        check(result)
          ..unused.qualifiedNames.deepEquals(['deadCaller', 'markedButUnused'])
          // Each finding names at most one referrer, so `singleOrNull` shows
          // them all.
          ..has(
            'referrer counts',
            (f) => f.testOnly.map((d) => d.onlyReferencedFrom.length),
          ).every(.it()..isLessOrEqual(1))
          ..has(
            'testOnly with referrers',
            (f) => f.testOnly.map(
              (d) => (d.qualifiedName, d.onlyReferencedFrom.singleOrNull),
            ),
          ).deepEquals([
            ('calledOnlyFromTests', null),
            ('calledFromIntegrationTest', null),
            ('calledFromPatrolTest', null),
            ('mentionedInDocsAndTests', null),
            // Only dead code calls it outside the tests.
            if (transitive) ('calledFromTestsAndDeadCode', null),
            // Reported once, without its member.
            ('OnlyTestsConstruct', null),
            ('Mixed.onlyTestsCall', null),
            ('Channel.tests', null),
            ('ConstructedInTests.named', null),
            ('TestOnlyGetter.doubledInTests', null),
            ('startsChain', null),
            if (transitive) ...[
              ('_continuesChain', referrer('startsChain', 88)),
              ('endsChain', referrer('_continuesChain', 93)),
              ('cycleStart', null),
              ('cycleEnd', referrer('cycleStart', 107)),
              (
                '_Local',
                referrer('visibleForTesting', 20, localAnnotationFile),
              ),
              (
                'visibleForTesting',
                referrer('markedByLocalAnnotation', 23, localAnnotationFile),
              ),
            ],
            // Its `visibleForTesting` is not the one from `package:meta`.
            ('markedByLocalAnnotation', null),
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

      check(
        result.testOnly.map((d) => d.qualifiedName),
      ).deepEquals(['Helper.run']);
    },
  );
}
