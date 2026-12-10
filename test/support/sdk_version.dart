/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:pub_semver/pub_semver.dart';

/// The version of the Dart SDK that runs the tests, which is also the version
/// of the analysis server that `LspClient.start` starts by default.
final sdkVersion = Version.parse(Platform.version.split(' ').first);
