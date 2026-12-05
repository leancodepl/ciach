/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:ciach/src/lsp/server_bugs.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:test/test.dart';

void main() {
  /// Whether [bug] affects a server of each of [versions].
  Map<String?, bool> affected(ServerBug bug, List<String?> versions) => {
    for (final version in versions)
      version: bug.affects(version?.let(Version.parse)),
  };

  test(
    '`missedOperatorUses` affects a server before 3.15.0-125.0.dev, one that reports no version and a build of the `main` branch',
    () {
      expect(
        affected(.missedOperatorUses, [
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
}
