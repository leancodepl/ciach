/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:pub_semver/pub_semver.dart';

/// Returns [version] parsed, or `null` when it isn't a semantic version, such
/// as `3.14`.
Version? parsedVersion(String version) {
  try {
    return .parse(version);
  } on FormatException {
    return null;
  }
}
