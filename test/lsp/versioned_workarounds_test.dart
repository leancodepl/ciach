/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/versioned_workarounds.dart';
import 'package:test/test.dart';

import '../support/failing_references_server.dart';

void main() {
  late Directory tmp;

  setUp(() {
    tmp = .systemTemp.createTempSync('ciach_workarounds_test');
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  /// Whether a server that reports each of [versions] needs [workaround].
  Future<Map<String?, bool>> neededBy(
    VersionedWorkaround workaround,
    List<String?> versions,
  ) async => {
    for (final version in versions)
      version: await _neededByServerOf(tmp, workaround, version),
  };

  test(
    '`operatorRenaming` is needed by a server before 3.15.0-125.0.dev, one that reports no version and a build of the `main` branch',
    () async {
      expect(
        await neededBy(.operatorRenaming, [
          null,
          '3.14',
          '3.14.2',
          '3.15.0-124.0.dev',
          '3.15.0-125.0.dev',
          '3.15.0-196.0.dev',
          '3.15.0',
          '3.16.0-edge',
          '3.16.0-edge.0123abc',
        ]),
        {
          null: true,
          '3.14': true,
          '3.14.2': true,
          '3.15.0-124.0.dev': true,
          '3.15.0-125.0.dev': false,
          '3.15.0-196.0.dev': false,
          '3.15.0': false,
          '3.16.0-edge': true,
          '3.16.0-edge.0123abc': true,
        },
      );
    },
  );

  test(
    '`redirectingFactoryTargets` is needed by a server before 3.14.0-75.0.dev',
    () async {
      expect(
        await neededBy(.redirectingFactoryTargets, [
          '3.13.7',
          '3.14.0-52.0.dev',
          '3.14.0-75.0.dev',
          '3.14.0',
        ]),
        {
          '3.13.7': true,
          '3.14.0-52.0.dev': true,
          '3.14.0-75.0.dev': false,
          '3.14.0': false,
        },
      );
    },
  );
}

/// Whether a server that reports [version] needs [workaround].
Future<bool> _neededByServerOf(
  Directory dir,
  VersionedWorkaround workaround,
  String? version,
) async {
  final client = await LspClient.start(
    dartExecutable: failingReferencesServer(dir, version: version),
  );
  try {
    await client.initialize(dir.uri);
    return client.needsWorkaround(workaround);
  } finally {
    await client.dispose();
  }
}
