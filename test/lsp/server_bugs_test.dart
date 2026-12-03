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
    '`missedReferences` affects a server before 3.14.0, its dev builds included, and one that reports no version',
    () {
      expect(
        affected(.missedReferences, [
          null,
          '3.13.7',
          '3.14.0-300.0.dev',
          '3.14.0',
          '3.14.2',
          '3.15.0-196.0.dev',
        ]),
        {
          null: true,
          '3.13.7': true,
          '3.14.0-300.0.dev': true,
          '3.14.0': false,
          '3.14.2': false,
          '3.15.0-196.0.dev': false,
        },
      );
    },
  );

  test(
    '`missedOperatorUses` affects a server before 3.15.0-125.0.dev and one that reports no version',
    () {
      expect(
        affected(.missedOperatorUses, [
          null,
          '3.14.2',
          '3.15.0-124.0.dev',
          '3.15.0-125.0.dev',
          '3.15.0-196.0.dev',
          '3.15.0',
        ]),
        {
          null: true,
          '3.14.2': true,
          '3.15.0-124.0.dev': true,
          '3.15.0-125.0.dev': false,
          '3.15.0-196.0.dev': false,
          '3.15.0': false,
        },
      );
    },
  );
}
