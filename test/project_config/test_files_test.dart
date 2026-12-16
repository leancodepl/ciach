/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/project_config/test_files.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late String root;

  void write(String path, String contents) => File(p.join(root, path))
    ..createSync(recursive: true)
    ..writeAsStringSync(contents);

  setUp(() {
    root = Directory.systemTemp.createTempSync('ciach_test_files_').path;
    addTearDown(() => Directory(root).deleteSync(recursive: true));
  });

  /// Returns the paths among [paths], relative to the temporary root, that
  /// a new [TestFiles] counts as test files.
  Set<String> testFilesAmong(List<String> paths) {
    final testFiles = TestFiles();
    return {
      for (final path in paths)
        if (testFiles.contains(p.join(root, path))) path,
    };
  }

  test(
    'counts the files in `test/`, `integration_test/`, `test_driver/` and `patrol_test/` of a package, and no others',
    () {
      write('pubspec.yaml', 'name: app\n');
      expect(
        testFilesAmong([
          'test/a_test.dart',
          'test/src/helpers.dart',
          'integration_test/app_test.dart',
          'test_driver/driver.dart',
          'patrol_test/login_test.dart',
          'lib/main.dart',
          'lib/test/fake.dart',
          'bin/test.dart',
          'tool/test/run.dart',
        ]),
        {
          'test/a_test.dart',
          'test/src/helpers.dart',
          'integration_test/app_test.dart',
          'test_driver/driver.dart',
          'patrol_test/login_test.dart',
        },
      );
    },
  );

  test(
    'counts the files in the directory that `test_directory` under `patrol:` names, also a nested one',
    () {
      write('pubspec.yaml', '''
name: app
patrol:
  app_name: App
  test_directory: tests/patrol
''');
      expect(
        testFilesAmong([
          'tests/patrol/login_test.dart',
          'tests/unit/a_test.dart',
          'patrol_test/login_test.dart',
        ]),
        {'tests/patrol/login_test.dart', 'patrol_test/login_test.dart'},
      );
    },
  );

  test(
    'reads the test directories of the package that contains the file, not of the packages around it',
    () {
      write('pubspec.yaml', '''
name: workspace
patrol:
  test_directory: e2e
''');
      write('packages/feature/pubspec.yaml', 'name: feature\n');
      expect(
        testFilesAmong([
          'packages/feature/test/a_test.dart',
          'packages/feature/lib/feature.dart',
          'packages/feature/e2e/flow_test.dart',
          'packages/test/lib/fake.dart',
          'e2e/flow_test.dart',
        ]),
        {'packages/feature/test/a_test.dart', 'e2e/flow_test.dart'},
      );
    },
  );

  test('counts no file outside a package', () {
    expect(testFilesAmong(['test/a_test.dart']), isEmpty);
  });
}
