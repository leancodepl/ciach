/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/collect/annotation_packages.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/package_config.dart';
import '../support/package_server.dart';
import '../support/temp_dir.dart';

void main() {
  test(
    'resolves the package of each annotation that a rule names, and of no other',
    () async {
      const source = '''
import 'dart:core' as core;
import 'dart:js_interop' as js;
import 'local.dart' as local;

@core.pragma('vm:entry-point') void a() {}
@js.JSExport() class B {}
@local.JSExport() class C {}
@core.Deprecated('x') void d() {}
''';
      final root = createTempDir()
        ..write('.dart_tool/package_config.json', packageConfig({'app': '.'}))
        ..write('lib/local.dart', '''
class JSExport {
  const JSExport();
}
''');
      final path = p.join(root.path, 'lib', 'uses.dart');
      final client = await startServer(root);
      root.write('lib/uses.dart', source);
      client.didOpen(File(path).uri, source);
      final lines = source.split('\n');
      final tokens = await client.semanticTokens(File(path).uri, lines);
      final packages = AnnotationPackages(.new(const []));

      await packages.resolve(client, path, 'lib/uses.dart', tokens);

      check({
        for (final (i, line) in lines.indexed)
          if (packages.packagesOf(path, tokens.where((t) => t.line == i))
              case final found when found.isNotEmpty)
            line: found.values,
      }).deepEquals({
        "@core.pragma('vm:entry-point') void a() {}": ['dart:core'],
        '@js.JSExport() class B {}': ['dart:js_interop'],
        '@local.JSExport() class C {}': ['app'],
      });
    },
  );
}
