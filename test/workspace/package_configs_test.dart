/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:convert';
import 'dart:io';

import 'package:ciach/src/workspace/package_configs.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../support/package_config.dart';

void main() {
  late Directory tmp;

  String path(String relative) => p.normalize(p.join(tmp.path, relative));

  void write(String relative, String contents) => File(path(relative))
    ..createSync(recursive: true)
    ..writeAsStringSync(contents);

  setUp(() => tmp = .systemTemp.createTempSync('ciach_package_configs_'));

  tearDown(() => tmp.deleteSync(recursive: true));

  const inWorkspace = 'ws/.dart_tool/package_config.json';
  const inNested = 'ws/app/nested/.dart_tool/package_config.json';

  test(
    'adds its path to the package config of a parent directory and of a nested package',
    () {
      final workspace = packageConfig({'app': 'app'});
      final nested = packageConfig({'nested': '.'});
      write(inWorkspace, workspace);
      write('ws/app/pubspec.yaml', 'name: app');
      write(inNested, nested);
      write('ws/app/nested/lib/a.dart', '');
      write('ws/other/.dart_tool/package_config.json', nested);
      write('ws/other/lib/a.dart', '');

      expect(
        packageConfigsWithPath(
          path('ws/app'),
        ).map((path, content) => .new(path, jsonDecode(content))),
        {
          path(inWorkspace): {
            ...jsonDecode(workspace) as Map<String, Object?>,
            'ciachPath': path(inWorkspace),
          },
          path(inNested): {
            ...jsonDecode(nested) as Map<String, Object?>,
            'ciachPath': path(inNested),
          },
        },
      );
    },
  );

  test('leaves out a package config that is not a JSON map', () {
    write(inWorkspace, 'not JSON');
    write(inNested, '[]');
    write('ws/app/nested/lib/a.dart', '');

    expect(packageConfigsWithPath(path('ws')), isEmpty);
  });
}
