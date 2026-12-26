/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/temp_package.dart';

void main() {
  test(
    'the real server reports that it restarts the analysis when the `package_config.json` changes',
    () async {
      final package = writeTempPackage('pkg', {'lib/a.dart': 'class A {}\n'});
      final client = await LspClient.start();
      addTearDown(client.dispose);
      await client.initialize(package.uri);
      await client.waitForAnalysisComplete();
      final config = File(
        p.join(package.path, '.dart_tool', 'package_config.json'),
      );
      final content = config.readAsStringSync();

      Future<void> changeUntilRestarted() async {
        while (true) {
          config.writeAsStringSync(content);
          // The server gets the change from the file system some time later.
          await Future<void>.delayed(const .new(milliseconds: 500));
          await client.checkAnalysisNotRestarted();
        }
      }

      await check(
        changeUntilRestarted().timeout(const .new(minutes: 1)),
      ).throws<AnalysisRestartedException>();
    },
  );
}
