/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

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
      'reports the declarations that only tests use apart from the unused ones, with `transitive` also what only they use, naming it, and leaves out what `@visibleForTesting` from `package:meta` marks (transitive: $transitive)',
      () async {
        final result = await Ciach(
          .new(
            rootPath: examplePath,
            includeGlobs: fixture,
            transitive: transitive,
          ),
        ).run();

        expect(result.unused.map((d) => d.qualifiedName), [
          'deadCaller',
          'markedButUnused',
        ]);
        // Each finding names at most one referrer, so `singleOrNull` shows
        // them all.
        expect(result.testOnly.map((d) => d.onlyReferencedFrom.length), [
          for (final _ in result.testOnly) lessThanOrEqualTo(1),
        ]);
        expect(
          result.testOnly.map(
            (d) => (d.qualifiedName, d.onlyReferencedFrom.singleOrNull),
          ),
          [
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
          ],
        );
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

      expect(result.testOnly.map((d) => d.qualifiedName), ['Helper.run']);
    },
  );
}
