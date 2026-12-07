/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/versioned_workarounds.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:test/test.dart';

import '../support/sdk_version.dart';

void main() {
  /// Whether a server of each of [versions] needs [workaround].
  Map<String?, bool> neededBy(
    VersionedWorkaround workaround,
    List<String?> versions,
  ) => {
    for (final version in versions)
      version: workaround.isNeededBy(version?.let(Version.parse)),
  };

  test(
    '`operatorRenaming` is needed by a server before 3.15.0-125.0.dev, one that reports no version and a build of the `main` branch',
    () {
      expect(
        neededBy(.operatorRenaming, [
          null,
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
    '`needsWorkaround` judges a workaround by the version that the server reports',
    () async {
      final tmp = Directory.systemTemp.createTempSync('ciach_workarounds_test');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final client = await LspClient.start();
      addTearDown(client.dispose);
      await client.initialize(tmp.uri);

      expect(
        client.needsWorkaround(.operatorRenaming),
        VersionedWorkaround.operatorRenaming.isNeededBy(sdkVersion),
      );
    },
  );
}
