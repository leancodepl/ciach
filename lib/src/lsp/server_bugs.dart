/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// The bugs of the analysis server that ciach works around, each with the
/// first Dart SDK version that fixes it. `doc/upstream_bugs.md` links the
/// issues and the fixes.
library;

import 'package:pub_semver/pub_semver.dart';

enum ServerBug {
  /// Find All References misses some uses in another file, such as an object
  /// pattern (`A(foo: _)`) or a dot shorthand (`.foo`) next to a local
  /// variable of the same name: dart-lang/sdk#63903 and dart-lang/sdk#63944.
  /// ciach then looks up the possible uses with Go to Definition.
  missedReferences('3.14.0'),

  /// Find All References misses the uses of an operator in another file and
  /// in a relational pattern (`case < const A()`): dart-lang/sdk#64629 and
  /// dart-lang/sdk#64630. ciach then renames the operator and reads the
  /// compile errors that this causes.
  missedOperatorUses('3.15.0-125.0.dev');

  const ServerBug(this._fixedIn);

  final String _fixedIn;

  /// Whether a server of [version] has this bug. A server that doesn't report
  /// its version is taken to have it.
  bool affects(Version? version) =>
      version == null || version < Version.parse(_fixedIn);
}
