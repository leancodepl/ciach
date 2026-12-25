/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

/// Creates a directory that is deleted after the test or, when `setUpAll`
/// calls this, after the last test of the group.
Directory createTempDir() {
  final directory = Directory.systemTemp.createTempSync('ciach_test_');
  addTearDown(() => directory.deleteSync(recursive: true));
  return directory;
}

extension WriteFile on Directory {
  /// Writes [contents] to the file at [path], which is relative to this
  /// directory, and creates the directories that it is in.
  void write(String path, String contents) => File(p.join(this.path, path))
    ..createSync(recursive: true)
    ..writeAsStringSync(contents);
}
