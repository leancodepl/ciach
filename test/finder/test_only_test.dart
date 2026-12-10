/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:ciach/ciach.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/temp_package.dart';

void main() {
  const fixture = ['lib/scenarios/test_only*.dart'];
  final examplePath = p.join(Directory.current.path, 'example');

  for (final transitive in [true, false]) {
    test(
      'reports the declarations that only tests use apart from the unused ones, and leaves out those that `@visibleForTesting` from `package:meta` marks (transitive: $transitive)',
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
        expect(result.testOnly.map((d) => d.qualifiedName), [
          'calledOnlyFromTests',
          'calledFromIntegrationTest',
          'calledFromPatrolTest',
          'mentionedInDocsAndTests',
          // Only dead code calls it outside the tests.
          if (transitive) 'calledFromTestsAndDeadCode',
          // Reported once, without its member.
          'OnlyTestsConstruct',
          'Mixed.onlyTestsCall',
          'Channel.tests',
          'ConstructedInTests.named',
          'TestOnlyGetter.doubledInTests',
          // Its `visibleForTesting` is not the one from `package:meta`.
          'markedByLocalAnnotation',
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

      expect(result.testOnly.map((d) => d.qualifiedName), ['Helper.run']);
    },
  );
}
