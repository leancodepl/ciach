/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// The workarounds for bugs of the analysis server that a known Dart SDK
/// version fixes, each with that version. `doc/upstream_bugs.md` links the
/// issues and the fixes.
library;

import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:pub_semver/pub_semver.dart';

enum VersionedWorkaround {
  /// Renames each operator and reads the compile errors that this causes,
  /// because the reference search misses the uses of an operator in another
  /// file and in a relational pattern (`case < const A()`):
  ///
  /// - [dart-lang/sdk#64629](https://github.com/dart-lang/sdk/issues/64629)
  /// - [dart-lang/sdk#64630](https://github.com/dart-lang/sdk/issues/64630)
  operatorRenaming('3.15.0-125.0.dev'),

  /// Finds the targets of redirecting factories in the source, because the
  /// reference search skips a file that names a class only as such a target.
  /// The bug has no issue of its own. 3.14.0-75.0.dev is the first published
  /// version without it, and 3.14.0-52.0.dev still has it.
  redirectingFactoryTargets('3.14.0-75.0.dev');

  const VersionedWorkaround(this._fixedIn);

  /// The first Dart SDK version that fixes the bug.
  final String _fixedIn;
}

extension VersionedWorkarounds on LspClient {
  /// Whether this server needs [workaround], judged by the version that it
  /// reports. A server that doesn't report its version needs it. So does a
  /// build of the SDK's `main` branch, whose version ends in `-edge` or
  /// `-edge.<hash>` and can come from any commit.
  bool needsWorkaround(VersionedWorkaround workaround) =>
      switch (serverVersion) {
        null || Version(preRelease: [String(), ...]) => true,
        final version => version < .parse(workaround._fixedIn),
      };
}
