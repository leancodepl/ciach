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
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/package_config.dart';
import '../support/temp_dir.dart';

void main() {
  late Directory tempDir;
  late LspClient client;

  setUpAll(() async {
    tempDir = createTempDir()
      ..write('.dart_tool/package_config.json', packageConfig({'app': '.'}))
      ..write('lib/local.dart', '''
class JSExport {
  const JSExport();
}
''');
    client = await LspClient.start();
    addTearDown(client.dispose);
    await client.initialize(tempDir.uri);
    await client.waitForAnalysisComplete();
  });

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
      final path = p.join(tempDir.path, 'lib', 'uses.dart');
      File(path).writeAsStringSync(source);
      client.didOpen(File(path).uri, source);
      final tokens = await client.semanticTokens(
        File(path).uri,
        source.split('\n'),
      );
      final packages = AnnotationPackages(.new(const []));

      await packages.resolve(client, path, 'lib/uses.dart', tokens);

      check({
        for (final (line, _) in source.split('\n').indexed)
          line: packages
              .packagesOf(path, tokens.where((token) => token.line == line))
              .values,
      }).deepEquals({
        0: <String>[],
        1: <String>[],
        2: <String>[],
        3: <String>[],
        4: ['dart:core'],
        5: ['dart:js_interop'],
        6: ['app'],
        7: <String>[],
        8: <String>[],
      });
    },
  );
}
