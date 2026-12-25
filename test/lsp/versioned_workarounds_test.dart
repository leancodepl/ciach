/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/versioned_workarounds.dart';
import 'package:test/scaffolding.dart';

import '../support/failing_references_server.dart';
import '../support/temp_dir.dart';

void main() {
  test(
    '`operatorRenaming` is needed by a server before 3.15.0-125.0.dev, one that reports no version and a build of the `main` branch',
    () async {
      const expected = {
        null: true,
        '3.14': true,
        '3.14.2': true,
        '3.15.0-124.0.dev': true,
        '3.15.0-125.0.dev': false,
        '3.15.0-196.0.dev': false,
        '3.15.0': false,
        '3.16.0-edge': true,
        '3.16.0-edge.0123abc': true,
      };

      check({
        for (final version in expected.keys)
          version: await _isNeededBy(version, .operatorRenaming),
      }).deepEquals(expected);
    },
  );
}

/// Whether a server that reports [version] needs [workaround].
Future<bool> _isNeededBy(
  String? version,
  VersionedWorkaround workaround,
) async {
  final directory = createTempDir();
  final client = await LspClient.start(
    dartExecutable: failingReferencesServer(directory, version: version),
  );
  try {
    await client.initialize(directory.uri);
    return client.needsWorkaround(workaround);
  } finally {
    await client.dispose();
  }
}
