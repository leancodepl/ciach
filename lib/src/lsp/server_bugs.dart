/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// The bugs of the analysis server that ciach works around only on the
/// versions that have them, each with the first Dart SDK version that fixes
/// it. `doc/upstream_bugs.md` links the issues and the fixes.
library;

import 'package:pub_semver/pub_semver.dart';

enum ServerBug {
  /// The reference search misses the uses of an operator in another file and
  /// in a relational pattern (`case < const A()`): dart-lang/sdk#64629 and
  /// dart-lang/sdk#64630.
  missedOperatorUses('3.15.0-125.0.dev');

  const ServerBug(this._fixedIn);

  final String _fixedIn;

  /// Whether a server of [version] has this bug. A server that doesn't report
  /// its version is taken to have it. So is a build of the SDK's `main`
  /// branch, such as `3.16.0-edge.0123abc`, which can come from any commit.
  bool affects(Version? version) => switch (version) {
    null || Version(preRelease: [String(), ...]) => true,
    final version => version < Version.parse(_fixedIn),
  };
}
