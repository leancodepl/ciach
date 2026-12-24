/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:convert';
import 'dart:io';

import 'package:ciach/src/workspace/file_discovery.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:path/path.dart' as p;

/// Returns every `package_config.json` that applies to a file under [root],
/// with its own path added, keyed by path.
///
/// The analysis server keeps the references of each file in a cache on disk.
/// The key has the content of the `package_config.json`, but not its path. A
/// package names itself there by the relative path `../`, so a copy of the
/// package gets the references that the server found at the first path, and
/// its code looks unused. ciach sends the added path to the server as an
/// unsaved edit, so each copy gets a key of its own, and the files on disk
/// don't change.
///
/// Leaves out a file that can't be read or parsed.
Map<String, String> packageConfigsWithPath(String root) {
  final packages = PackageResolver();
  final directories = {
    root,
    // The scan reports the directories that can't be listed.
    for (final file in filesUnder(.new(root), onUnlistable: (_) {}))
      p.dirname(file),
  };
  return {
    for (final path in directories.map(packages.configPathOf).nonNulls.toSet())
      path: ?_withPath(path),
  };
}

/// The content of the JSON file at [path] with [path] added, or `null` when
/// the content isn't a JSON map.
String? _withPath(String path) {
  try {
    return switch (jsonDecode(File(path).readAsStringSync())) {
      final Map<String, Object?> config => jsonEncode({
        ...config,
        'ciachPath': path,
      }),
      _ => null,
    };
  } on FormatException {
    return null;
  } on FileSystemException {
    return null;
  }
}
